package main

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/testcontainers/testcontainers-go"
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
