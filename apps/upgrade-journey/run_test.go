package main

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/testcontainers/testcontainers-go"
	"github.com/weaviate/weaviate-go-client/v5/weaviate"
)

type runningNode struct {
	testcontainers.Container
	stopped bool
}

func (n *runningNode) Terminate(context.Context, ...testcontainers.TerminateOption) error {
	n.stopped = true
	return errors.New("stopped")
}

func Test_startOrUpgrade_failedDownloadStopsNoNode(t *testing.T) {
	bin := t.TempDir()
	for name, script := range map[string]string{"docker": "#!/bin/bash\nexit 1\n", "sleep": "#!/bin/bash\n"} {
		if err := os.WriteFile(filepath.Join(bin, name), []byte(script), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	t.Setenv("PATH", bin+":"+os.Getenv("PATH"))

	node := &runningNode{}
	c := &cluster{nodeCount: 1, containers: []testcontainers.Container{node}}
	if err := startOrUpgrade(context.Background(), c, 1, "1.40.8"); err == nil {
		t.Fatal("want an error when the image cannot be downloaded")
	}
	if node.stopped {
		t.Fatal("a node was stopped before its new image was there")
	}
}

func Test_do_failsWhenVerifyFails(t *testing.T) {
	bin := t.TempDir()
	if err := os.WriteFile(filepath.Join(bin, "docker"), []byte("#!/bin/bash\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", bin+":"+os.Getenv("PATH"))

	// accepts the schema and the import, then finds nothing
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		if r.URL.Path == "/v1/graphql" {
			w.Write([]byte(`{"data": {"Get": {"Collection": []}}}`))
			return
		}
		w.Write([]byte(`{}`))
	}))
	defer server.Close()

	versions, verifyRetryDelay = []string{"1.40.8"}, 0
	client := weaviate.New(weaviate.Config{Host: strings.TrimPrefix(server.URL, "http://"), Scheme: "http"})
	_, err := do(context.Background(), client, &cluster{})
	if err == nil || !strings.HasPrefix(err.Error(), "verify 1.40.8: ") {
		t.Fatalf("want the verify error of 1.40.8, got %v", err)
	}
}

func Test_printLogs_skipsMissingContainers(t *testing.T) {
	printLogs(context.Background(), make([]testcontainers.Container, 3))
}

func Test_telemetrySinkBaseImage_matchesDockerfile(t *testing.T) {
	dockerfile, err := os.ReadFile("../telemetry-sink/Dockerfile")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(string(dockerfile), "FROM "+telemetrySinkBaseImage+"\n") {
		t.Fatalf("telemetry-sink is not built on %s", telemetrySinkBaseImage)
	}
}
