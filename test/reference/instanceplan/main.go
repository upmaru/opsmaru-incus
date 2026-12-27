// Decodes create requests with the pinned request type and reads memory
// limits with the pinned parser, for instance_plan_reference_test.exs.
package main

import (
	"encoding/json"
	"os"

	"github.com/lxc/incus/v7/shared/api"
	"github.com/lxc/incus/v7/shared/units"
)

type request struct {
	NilProfiles          bool              `json:"nil_profiles"`
	ForwardedNilProfiles bool              `json:"forwarded_nil_profiles"`
	Forwarded            api.InstancesPost `json:"forwarded"`
}

func fail(err error) {
	if err != nil {
		panic(err)
	}
}

func decode(raw json.RawMessage) request {
	var post, forwarded api.InstancesPost
	fail(json.Unmarshal(raw, &post))

	// A cluster member forwards the decoded request to another one.
	again, err := json.Marshal(post)
	fail(err)
	fail(json.Unmarshal(again, &forwarded))

	return request{post.Profiles == nil, forwarded.Profiles == nil, forwarded}
}

func main() {
	var input struct {
		Requests []json.RawMessage `json:"requests"`
		Memory   []string          `json:"memory"`
	}

	raw, err := os.ReadFile(os.Args[1])
	fail(err)
	fail(json.Unmarshal(raw, &input))

	requests := []request{}
	for _, raw := range input.Requests {
		requests = append(requests, decode(raw))
	}

	memory := map[string]*int64{}
	for _, value := range input.Memory {
		memory[value] = nil
		size, err := units.ParseByteSizeString(value)
		if err == nil && size > 0 {
			memory[value] = &size
		}
	}

	fail(json.NewEncoder(os.Stdout).Encode(map[string]any{"requests": requests, "memory": memory}))
}
