defmodule Opsmaru.Incus.ReleaseScriptsTest do
  # Drives the release workflow's scripts against a fake Hex API and a fake
  # GitHub API with short wait settings, so their decisions are checked
  # without the network.
  use ExUnit.Case, async: true

  @scripts Path.expand("../.github/scripts", __DIR__)
  @version "0.2.1"
  @release "/api/packages/opsmaru_incus/releases/#{@version}"

  defmodule FakeHex do
    @moduledoc false
    # Answers from a list of phases. Each phase maps a path to a response;
    # every request (one per state read) moves to the next phase, and the
    # last phase repeats.
    #
    # A timeline instead holds each phase for a while: `{milliseconds, phase}`
    # until that long has passed since the first state read that saw it, and
    # `{:read, phase}` until one state read has used it. Phases change only
    # at the start of a state read, so a slow runner cannot skip one.
    import Plug.Conn

    def init(state), do: state

    def call(conn, state) do
      authorization = get_req_header(conn, "authorization")
      path = conn.request_path

      response =
        Agent.get_and_update(state, fn current ->
          current = advance(current)
          phase = phase(current)
          log = [{path, authorization} | current.log]
          {Map.get(phase, path, {404, %{}}), %{current | log: log}}
        end)

      case response do
        :hang ->
          Process.sleep(3_000)
          send_resp(conn, 200, "{}")

        {status, body} ->
          conn
          |> put_resp_content_type("application/json")
          |> send_resp(status, Jason.encode!(body))
      end
    end

    defp advance(%{timeline: nil, index: index} = current), do: %{current | index: index + 1}

    defp advance(%{timeline: timeline} = current) do
      now = System.monotonic_time(:millisecond)
      current = %{current | started: current.started || now}

      current =
        if current.index + 1 < length(timeline) and
             held?(Enum.at(timeline, current.index), current, now),
           do: advance(%{current | index: current.index + 1, started: now, reads: 0}),
           else: current

      %{current | reads: current.reads + 1}
    end

    defp held?({:read, _phase}, current, _now), do: current.reads >= 1
    defp held?({ms, _phase}, current, now), do: now - current.started >= ms

    defp phase(%{timeline: nil, phases: phases, index: index}),
      do: Enum.at(phases, min(index, length(phases) - 1))

    defp phase(%{timeline: timeline, index: index}), do: timeline |> Enum.at(index) |> elem(1)
  end

  defmodule FakeGitHub do
    @moduledoc false
    # Answers `{method, path}` from a route table. A route is one response, or
    # a list answered in turn whose last entry repeats. Unrouted requests get
    # 404. Every request is logged with its authorization header and body.
    import Plug.Conn

    def init(state), do: state

    def call(conn, state) do
      {:ok, body, conn} = read_body(conn)
      key = {conn.method, conn.request_path}
      authorization = get_req_header(conn, "authorization")

      {status, response} =
        Agent.get_and_update(state, fn current ->
          hit = Map.get(current.hits, key, 0)

          response =
            case Map.get(current.routes, key, {404, %{"message" => "Not Found"}}) do
              [_ | _] = list -> Enum.at(list, min(hit, length(list) - 1))
              response -> response
            end

          log = [{conn.method, conn.request_path, authorization, body} | current.log]
          {response, %{current | hits: Map.put(current.hits, key, hit + 1), log: log}}
        end)

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(status, Jason.encode!(response))
    end
  end

  setup context do
    root = Path.join(System.tmp_dir!(), "release-scripts-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)

    {:ok, state} =
      Agent.start_link(fn ->
        %{phases: [%{}], timeline: nil, index: -1, started: nil, reads: 0, log: []}
      end)

    ref = {__MODULE__, context.test}

    {:ok, _} =
      Plug.Cowboy.http(FakeHex, state, ip: {127, 0, 0, 1}, port: 0, ref: ref)

    on_exit(fn -> Plug.Cowboy.shutdown(ref) end)
    %{root: root, state: state, api: "http://127.0.0.1:#{:ranch.get_port(ref)}/api"}
  end

  defp phases(context, phases),
    do:
      Agent.update(
        context.state,
        &%{&1 | phases: phases, timeline: nil, index: -1, started: nil, reads: 0}
      )

  defp timeline(context, timeline),
    do:
      Agent.update(
        context.state,
        &%{&1 | timeline: timeline, index: 0, started: nil, reads: 0}
      )

  defp log(context), do: context.state |> Agent.get(& &1.log) |> Enum.reverse()

  defp run(context, script, env \\ []) do
    summary = Path.join(context.root, "summary-#{System.unique_integer([:positive])}")

    env =
      [
        {"HEX_API_URL", context.api},
        {"GITHUB_STEP_SUMMARY", summary},
        {"HEX_WAIT_INTERVAL", "0.2"},
        {"HEX_WAIT_TIMEOUT", "30"},
        {"HEX_DOCS_GRACE", "30"},
        {"HEX_WAIT_ERRORS", "5"},
        {"HEX_CONNECT_TIMEOUT", "2"},
        {"HEX_REQUEST_TIMEOUT", "2"}
      ]
      |> Map.new()
      |> Map.merge(Map.new(env))
      |> Enum.to_list()

    {output, status} =
      System.cmd("bash", [Path.join(@scripts, script), @version],
        env: env,
        stderr_to_stdout: true
      )

    {status, output, File.read(summary) |> elem_or_empty()}
  end

  defp elem_or_empty({:ok, text}), do: text
  defp elem_or_empty(_), do: ""

  defp live(has_docs), do: {200, %{"version" => @version, "has_docs" => has_docs}}

  defp state(output) do
    output
    |> String.split("\n", trim: true)
    |> Enum.flat_map(fn line ->
      case String.split(line, "=", parts: 2) do
        [key, value] when key in ["package", "docs"] -> [{key, value}]
        _ -> []
      end
    end)
    |> Map.new()
  end

  describe "hex-release-state.sh" do
    test "reads live, docs-missing and missing releases from the public endpoint without credentials",
         context do
      cases = [
        {%{@release => live(true)}, %{"package" => "live", "docs" => "live"}},
        {%{@release => live(false)}, %{"package" => "live", "docs" => "missing"}},
        # A release waiting for approval is not served, so it reads as missing.
        {%{}, %{"package" => "missing", "docs" => "missing"}}
      ]

      for {phase, expected} <- cases do
        phases(context, [phase])
        assert {0, output, _} = run(context, "hex-release-state.sh")
        assert state(output) == expected, inspect(phase)
      end

      assert log(context) == List.duplicate({@release, []}, 3)
    end

    test "an API key in the environment is never sent", context do
      phases(context, [%{@release => live(true)}])
      assert {0, _, _} = run(context, "hex-release-state.sh", [{"HEX_API_KEY", "unused-key"}])
      assert log(context) == [{@release, []}]
    end

    test "unexpected answers stop with an error instead of reporting a state", context do
      for phase <- [
            %{@release => {500, %{}}},
            %{@release => {401, %{}}},
            %{@release => {200, %{"version" => @version}}},
            %{@release => {200, %{"version" => @version, "has_docs" => "yes"}}}
          ] do
        phases(context, [phase])
        assert {status, output, _} = run(context, "hex-release-state.sh")
        assert status != 0, inspect(phase)
        assert output =~ "::error::"
        refute output =~ "package="
      end
    end

    test "a request that gets no answer fails within its bound", context do
      phases(context, [%{@release => :hang}])
      started = System.monotonic_time(:millisecond)
      assert {status, _, _} = run(context, "hex-release-state.sh", [{"HEX_REQUEST_TIMEOUT", "1"}])
      assert status != 0
      assert System.monotonic_time(:millisecond) - started < 4_000
    end
  end

  describe "wait-for-hex-release.sh" do
    test "an approved release not served yet is waited for until it is live", context do
      phases(context, [%{}, %{}, %{}, %{@release => live(true)}])

      assert {0, output, summary} = run(context, "wait-for-hex-release.sh")
      assert output =~ "package missing, docs missing"
      assert output =~ "package live, docs live"
      refute output =~ "::error::"
      assert summary == ""
    end

    test "missing docs fail only after the grace period once the package is live", context do
      docs_missing = %{@release => live(false)}
      phases(context, [docs_missing, docs_missing, %{@release => live(true)}])
      assert {0, _, _} = run(context, "wait-for-hex-release.sh", [{"HEX_DOCS_GRACE", "30"}])

      phases(context, [docs_missing])
      assert {1, _, summary} = run(context, "wait-for-hex-release.sh", [{"HEX_DOCS_GRACE", "1"}])
      assert summary =~ "live on Hex without docs"
    end

    test "the docs grace period restarts when the package stops being live", context do
      # Bash counts SECONDS in whole seconds. Each 1.8 s stretch of missing
      # docs starts at its first read and ends before the read that follows
      # 1.8 s later, so it measures at most 2 s; together they span at least
      # 3.6 s, which measures at least 3 s without the reset.
      missing_docs = %{@release => live(false)}

      timeline(context, [
        {1_800, missing_docs},
        {:read, %{}},
        {1_800, missing_docs},
        {:read, %{@release => live(true)}}
      ])

      assert {0, output, _} = run(context, "wait-for-hex-release.sh", [{"HEX_DOCS_GRACE", "3"}])
      assert output =~ "package missing, docs missing"
    end

    test "failed reads stop only when they repeat", context do
      error = %{@release => {500, %{}}}

      phases(context, [error, error, %{}, error, error, %{@release => live(true)}])
      assert {0, _, _} = run(context, "wait-for-hex-release.sh", [{"HEX_WAIT_ERRORS", "3"}])

      phases(context, [error])
      assert {1, _, summary} = run(context, "wait-for-hex-release.sh", [{"HEX_WAIT_ERRORS", "3"}])
      assert summary =~ "could not be read 3 times in a row"
    end

    test "the wait ends with the last state when it runs out", context do
      phases(context, [%{}])

      assert {1, _, summary} =
               run(context, "wait-for-hex-release.sh", [{"HEX_WAIT_TIMEOUT", "1"}])

      assert summary =~
               "did not serve opsmaru_incus #{@version} within 1 seconds of its approval (package missing, docs missing)"
    end
  end

  @repo "upmaru/opsmaru-incus"
  @sha "1111111111111111111111111111111111111111"
  @other "2222222222222222222222222222222222222222"
  @pulls "/repos/#{@repo}/commits/#{@sha}/pulls"
  @tag_ref "/repos/#{@repo}/git/ref/tags/v#{@version}"
  @refs "/repos/#{@repo}/git/refs"
  @changelog """
  # Changelog

  ## Unreleased

  ## #{@version} — 2026-12-04

  ### Fixed

  - Something.

  ## 0.2.0 — 2026-11-01

  - Older.
  """

  defp github(context) do
    {:ok, state} = Agent.start_link(fn -> %{routes: %{}, hits: %{}, log: []} end)
    ref = {__MODULE__, :github, context.test}

    {:ok, _} = Plug.Cowboy.http(FakeGitHub, state, ip: {127, 0, 0, 1}, port: 0, ref: ref)
    on_exit(fn -> Plug.Cowboy.shutdown(ref) end)

    checkout = Path.join(context.root, "checkout")
    File.mkdir_p!(checkout)
    File.write!(Path.join(checkout, "mix.exs"), ~s|  @version "#{@version}"\n|)
    File.write!(Path.join(checkout, "CHANGELOG.md"), @changelog)

    %{github: state, github_api: "http://127.0.0.1:#{:ranch.get_port(ref)}", checkout: checkout}
  end

  defp routes(context, routes), do: Agent.update(context.github, &%{&1 | routes: routes})

  defp requests(context),
    do: context.github |> Agent.get(& &1.log) |> Enum.reverse()

  defp run_github(context, args, env \\ []) do
    env =
      [
        {"GITHUB_API_URL", context.github_api},
        {"GITHUB_REPOSITORY", @repo},
        {"GITHUB_SHA", @sha},
        {"GH_TOKEN", "job-token"},
        {"RELEASE_PR_ATTEMPTS", "3"},
        {"RELEASE_PR_INTERVAL", "0"}
      ]
      |> Map.new()
      |> Map.merge(Map.new(env))
      |> Enum.to_list()

    [script | args] = args

    {output, status} =
      System.cmd("bash", [Path.join(@scripts, script) | args],
        env: env,
        cd: context.checkout,
        stderr_to_stdout: true
      )

    {status, output}
  end

  defp outputs(output) do
    output
    |> String.split("\n", trim: true)
    |> Enum.flat_map(fn line ->
      case String.split(line, "=", parts: 2) do
        [key, value] when key in ["release", "version", "tag"] -> [{key, value}]
        _ -> []
      end
    end)
    |> Map.new()
  end

  defp pull(overrides \\ %{}) do
    Map.merge(
      %{
        "number" => 110,
        "merged_at" => "2026-12-04T10:00:00Z",
        "merge_commit_sha" => @sha,
        "base" => %{"ref" => "main"},
        "head" => %{"ref" => "release/#{@version}", "repo" => %{"full_name" => @repo}}
      },
      overrides
    )
  end

  defp commit_ref(sha), do: {200, %{"object" => %{"type" => "commit", "sha" => sha}}}

  describe "release-merge.sh" do
    setup :github

    test "the merge of release/<version> into main is a release", context do
      routes(context, %{{"GET", @pulls} => {200, [pull()]}})

      assert {0, output} = run_github(context, ["release-merge.sh"])
      assert outputs(output) == %{"release" => "true", "version" => @version}
      assert output =~ "Pull request #110 (release/#{@version}) merged #{@sha}"

      assert requests(context) == [
               {"GET", @pulls, ["Bearer job-token"], ""},
               {"GET", @tag_ref, ["Bearer job-token"], ""}
             ]
    end

    test "a tag already at this merge is still a release; one elsewhere stops it", context do
      routes(context, %{{"GET", @pulls} => {200, [pull()]}, {"GET", @tag_ref} => commit_ref(@sha)})

      assert {0, output} = run_github(context, ["release-merge.sh"])
      assert outputs(output)["release"] == "true"

      routes(context, %{
        {"GET", @pulls} => {200, [pull()]},
        {"GET", @tag_ref} => commit_ref(@other)
      })

      assert {1, output} = run_github(context, ["release-merge.sh"])
      assert output =~ "Tag v#{@version} exists at #{@other}, not at this merge #{@sha}"
      refute output =~ "release="
    end

    test "other pushes to main are not releases, after the association is read again",
         context do
      unrelated = [
        [],
        [pull(%{"head" => %{"ref" => "hotfix/#{@version}", "repo" => %{"full_name" => @repo}}})],
        [pull(%{"head" => %{"ref" => "feature/x", "repo" => %{"full_name" => @repo}}})],
        [
          pull(%{
            "head" => %{
              "ref" => "release/#{@version}",
              "repo" => %{"full_name" => "fork/opsmaru-incus"}
            }
          })
        ],
        [pull(%{"base" => %{"ref" => "develop"}})],
        [pull(%{"merge_commit_sha" => @other})],
        [pull(%{"merged_at" => nil})]
      ]

      for pulls <- unrelated do
        Agent.update(context.github, &%{&1 | hits: %{}, log: []})
        routes(context, %{{"GET", @pulls} => {200, pulls}})

        assert {0, output} = run_github(context, ["release-merge.sh"])
        assert outputs(output) == %{"release" => "false"}, inspect(pulls)
        assert requests(context) |> Enum.map(&elem(&1, 1)) == List.duplicate(@pulls, 3)
      end
    end

    test "a merge GitHub has not associated yet is read again until it is", context do
      routes(context, %{{"GET", @pulls} => [{200, []}, {200, []}, {200, [pull()]}]})

      assert {0, output} = run_github(context, ["release-merge.sh"])
      assert outputs(output)["release"] == "true"
      assert output =~ "attempt 2/3"
    end

    test "a release merge that does not match mix.exs stops with an error", context do
      routes(context, %{
        {"GET", @pulls} =>
          {200,
           [pull(%{"head" => %{"ref" => "release/0.2.0", "repo" => %{"full_name" => @repo}}})]}
      })

      assert {1, output} = run_github(context, ["release-merge.sh"])
      assert output =~ "merged release/0.2.0, but mix.exs is at #{@version}"
      refute output =~ "release="
    end

    test "more than one merged release pull request stops with an error", context do
      routes(context, %{{"GET", @pulls} => {200, [pull(), pull(%{"number" => 111})]}})

      assert {1, output} = run_github(context, ["release-merge.sh"])
      assert output =~ "Found 2 merged release/ pull requests"
    end

    test "a release without a dated, non-empty changelog section stops with an error",
         context do
      routes(context, %{{"GET", @pulls} => {200, [pull()]}})

      for {changelog, message} <- [
            {"# Changelog\n\n## Unreleased\n\n- Something.\n", "no dated section"},
            {"# Changelog\n\n## #{@version} — Unreleased\n\n- Something.\n", "no dated section"},
            {"# Changelog\n\n## #{@version}\n\n- Something.\n", "no dated section"},
            {"# Changelog\n\n## #{@version} — 2026-12-04\n\n## 0.2.0 — 2026-11-01\n\n- Older.\n",
             "is empty"}
          ] do
        File.write!(Path.join(context.checkout, "CHANGELOG.md"), changelog)
        assert {1, output} = run_github(context, ["release-merge.sh"])
        assert output =~ message, changelog
        refute output =~ "release="
      end
    end

    test "unexpected answers from GitHub stop with an error", context do
      for response <- [{500, %{}}, {404, %{}}, {200, %{"message" => "not a list"}}] do
        routes(context, %{{"GET", @pulls} => response})
        assert {1, output} = run_github(context, ["release-merge.sh"])
        assert output =~ "::error::", inspect(response)
        refute output =~ "release="
      end

      routes(context, %{{"GET", @pulls} => {200, [pull()]}, {"GET", @tag_ref} => {500, %{}}})
      assert {1, output} = run_github(context, ["release-merge.sh"])
      assert output =~ "GitHub answered 500 when asked for tag v#{@version}"
    end
  end

  describe "release-tag.sh" do
    setup :github

    test "a missing tag is created at this merge", context do
      assert {0, output} = run_github(context, ["release-tag.sh", "check", @version])
      assert outputs(output) == %{"tag" => "missing"}

      routes(context, %{{"POST", @refs} => {201, %{}}})
      assert {0, output} = run_github(context, ["release-tag.sh", "create", @version])
      assert output =~ "Created tag v#{@version} at #{@sha}."

      assert {"POST", @refs, ["Bearer job-token"], body} = List.last(requests(context))
      assert Jason.decode!(body) == %{"ref" => "refs/tags/v#{@version}", "sha" => @sha}
    end

    test "a tag already at this merge is kept, lightweight or annotated", context do
      annotated = "/repos/#{@repo}/git/tags/3333"

      for routes <- [
            %{{"GET", @tag_ref} => commit_ref(@sha)},
            %{
              {"GET", @tag_ref} => {200, %{"object" => %{"type" => "tag", "sha" => "3333"}}},
              {"GET", annotated} => commit_ref(@sha)
            }
          ] do
        Agent.update(context.github, &%{&1 | log: []})
        routes(context, routes)

        assert {0, output} = run_github(context, ["release-tag.sh", "check", @version])
        assert outputs(output) == %{"tag" => "present"}
        assert {0, output} = run_github(context, ["release-tag.sh", "create", @version])
        assert output =~ "already exists at this merge"
        refute Enum.any?(requests(context), &(elem(&1, 0) == "POST"))
      end
    end

    test "a tag at another commit is never moved", context do
      annotated = "/repos/#{@repo}/git/tags/3333"

      for routes <- [
            %{{"GET", @tag_ref} => commit_ref(@other)},
            %{
              {"GET", @tag_ref} => {200, %{"object" => %{"type" => "tag", "sha" => "3333"}}},
              {"GET", annotated} => commit_ref(@other)
            }
          ] do
        Agent.update(context.github, &%{&1 | log: []})
        routes(context, routes)

        for mode <- ["check", "create"] do
          assert {1, output} = run_github(context, ["release-tag.sh", mode, @version])
          assert output =~ "Tag v#{@version} exists at #{@other}, not at this merge #{@sha}"
          refute output =~ "tag="
        end

        refute Enum.any?(requests(context), &(elem(&1, 0) == "POST"))
      end
    end

    test "a tag created meanwhile is accepted only when it is at this merge", context do
      routes(context, %{
        {"GET", @tag_ref} => [{404, %{}}, commit_ref(@sha)],
        {"POST", @refs} => {422, %{"message" => "Reference already exists"}}
      })

      assert {0, output} = run_github(context, ["release-tag.sh", "create", @version])
      assert output =~ "already exists at this merge"

      Agent.update(context.github, &%{&1 | hits: %{}})

      routes(context, %{
        {"GET", @tag_ref} => [{404, %{}}, commit_ref(@other)],
        {"POST", @refs} => {422, %{"message" => "Reference already exists"}}
      })

      assert {1, output} = run_github(context, ["release-tag.sh", "create", @version])
      assert output =~ "refused to create tag v#{@version} (422); it is at #{@other}"
    end

    test "unexpected answers from GitHub stop without creating the tag", context do
      for routes <- [
            %{{"GET", @tag_ref} => {500, %{}}},
            %{{"GET", @tag_ref} => {200, [%{"ref" => "refs/tags/v#{@version}.1"}]}},
            %{{"GET", @tag_ref} => {200, %{"object" => %{"type" => "tree", "sha" => @sha}}}}
          ] do
        Agent.update(context.github, &%{&1 | log: []})
        routes(context, routes)

        assert {1, output} = run_github(context, ["release-tag.sh", "create", @version])
        assert output =~ "::error::", inspect(routes)
        refute Enum.any?(requests(context), &(elem(&1, 0) == "POST"))
      end

      routes(context, %{{"POST", @refs} => {403, %{}}})
      assert {1, output} = run_github(context, ["release-tag.sh", "create", @version])
      assert output =~ "GitHub answered 403 when creating tag v#{@version}"
    end
  end
end
