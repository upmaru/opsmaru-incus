// Fixture-only driver of the unchanged pinned instance SFTP raw connection,
// used as a half-close client: it reads a greeting of the given length (so the
// gateway has taken the connection over), writes a request, ends its writing
// with TLS close_notify (tls.Conn.CloseWrite) and reads the answer to EOF.
// Stdin/stdout and the explicitly supplied private TLS fixture only.
package main

import (
	"context"
	"encoding/json"
	"io"
	"os"
	"time"

	incus "github.com/lxc/incus/v7/client"
)

func main() {
	var in struct {
		URL, CA, Cert, Key, Name string
		Greeting                 int
		Request                  []byte
	}
	if err := json.NewDecoder(os.Stdin).Decode(&in); err != nil {
		panic(err)
	}
	var out struct {
		Accepted, HalfClosed bool
		Greeting, Answer     []byte
		Error                string
	}
	defer func() { _ = json.NewEncoder(os.Stdout).Encode(&out) }()

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	server, err := incus.ConnectIncusWithContext(ctx, in.URL, &incus.ConnectionArgs{
		SkipGetEvents: true, TLSCA: in.CA, TLSClientCert: in.Cert, TLSClientKey: in.Key})
	if err != nil {
		out.Error = err.Error()
		return
	}
	conn, err := server.GetInstanceFileSFTPConn(in.Name)
	if err != nil {
		out.Error = err.Error()
		return
	}
	defer conn.Close()
	out.Accepted = true
	_ = conn.SetDeadline(time.Now().Add(10 * time.Second))
	out.Greeting = make([]byte, in.Greeting)
	if _, err := io.ReadFull(conn, out.Greeting); err != nil {
		out.Error = err.Error()
		return
	}
	if _, err := conn.Write(in.Request); err != nil {
		out.Error = err.Error()
		return
	}
	closer, ok := conn.(interface{ CloseWrite() error })
	if !ok {
		out.Error = "connection cannot half-close"
		return
	}
	if err := closer.CloseWrite(); err != nil {
		out.Error = err.Error()
		return
	}
	out.HalfClosed = true
	out.Answer, err = io.ReadAll(conn)
	if err != nil {
		out.Error = err.Error()
	}
}
