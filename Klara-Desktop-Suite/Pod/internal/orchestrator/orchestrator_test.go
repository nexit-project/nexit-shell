package orchestrator

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"

	"klara/pod/internal/bus"
	"klara/pod/internal/launcher"
	"klara/pod/internal/testbus"
	"klara/pod/internal/testimage"
)

func TestLifecycleOverTheBus(t *testing.T) {
	if exec.Command("systemctl", "--user", "show-environment").Run() != nil {
		t.Skip("no systemd user session")
	}
	root := t.TempDir()
	addr := testbus.Start(t)
	c := testbus.Connect(t, addr)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	seen := testbus.Signals(t, c, Name)
	next := func(want ...string) (string, []any) {
		t.Helper()
		for {
			select {
			case m := <-seen:
				name, ours := strings.CutPrefix(m.Name, Name+".")
				if !ours {
					continue
				}
				if !slices.Contains(want, name) {
					t.Fatalf("got %s %v, want %v", name, m.Body, want)
				}
				return name, m.Body
			case <-ctx.Done():
				t.Fatalf("no %v", want)
			}
		}
	}
	first := func(want string) map[string]any {
		t.Helper()
		_, body := next(want)
		var v map[string]any
		if err := bus.Decode(body[0], &v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	call := func(method string, args []any, out ...any) error {
		return bus.Call(ctx, c, Name, Path, method, args, out...)
	}

	s, err := New(Config{AppsDir: root + "/Applications", CacheDir: root + "/cache", RuntimeDir: root + "/rt"})
	if err != nil {
		t.Fatal(err)
	}
	go s.Run(ctx, testbus.Connect(t, addr))
	for call("List", nil) != nil && ctx.Err() == nil {
		time.Sleep(10 * time.Millisecond)
	}

	src := filepath.Join(root, "Paint.AppImage")
	testimage.Build(t, src, "paint", testimage.Desktop("Paint", "1"))
	var reply map[string]dbus.Variant
	if err := call("Install", []any{src, false}, &reply); err != nil {
		t.Fatal(err)
	}
	var item AppItem
	if err := bus.Decode(reply, &item); err != nil || item.Name != "Paint" {
		t.Fatalf("%v %+v", err, item)
	}
	if _, b := next("Installing"); b[1] != "Paint" || b[2] != int64(0) {
		t.Errorf("%v", b)
	}
	finished, registered := false, false
	for !finished || !registered {
		switch name, b := next("Installing", "AppRegistered", "InstallFinished"); name {
		case "InstallFinished":
			finished = true
			if b[1] != true || !registered {
				t.Errorf("%v", b)
			}
		case "AppRegistered":
			registered = true
			var it AppItem
			if bus.Decode(b[0], &it) != nil || it.PackageID != item.PackageID || it.IsRunning {
				t.Errorf("%v", b)
			}
		}
	}

	// The fixture's runtime is /bin/true: it starts, and ends with 0.
	var instance, cgroup string
	if err := call("Launch", []any{item.PackageID, map[string]dbus.Variant{}}, &instance, &cgroup); err != nil {
		t.Fatal(err)
	}
	// Empty if it ended before its cgroup was read.
	if pkg, id, ok := bus.ParseScope(cgroup); cgroup != "" && (!ok || pkg != item.PackageID || id != instance) {
		t.Errorf("cgroup %s", cgroup)
	}
	next("Starting")
	if v := first("Bound"); v["instance_id"] != instance || v["sha256"] == "" {
		t.Errorf("%v", v)
	}
	if v := first("Exited"); v["exit_code"] != 0.0 {
		t.Errorf("%v", v)
	}

	if err := call("Stop", []any{item.PackageID, "", false}); bus.AsError(err).Code != "not_running" {
		t.Error(err)
	}
	if err := call("Launch", []any{"nothing", map[string]dbus.Variant{}}); bus.AsError(err).Code != "not_found" {
		t.Error(err)
	}
	if err := call("Uninstall", []any{item.PackageID, false}); err != nil {
		t.Fatal(err)
	}
	next("AppRemoved")
	if _, err := os.Stat(item.FilePath); err == nil {
		t.Error("file kept")
	}
	if _, err := os.Stat(src); err != nil {
		t.Error("source deleted")
	}
}

func TestFailedStartIsReported(t *testing.T) {
	s := &Service{windows: map[int64]window{3: {"p", "ok"}}, opts: map[string]launcher.Options{}, known: map[string]bool{}}
	s.report(launcher.Exit{Instance: launcher.Instance{PackageID: "p", InstanceID: "ok"}})
	if len(s.windows) != 0 {
		t.Error("windows of an ended app stay")
	}
	if !mountFailed("fuse: failed\nCannot mount AppImage, please check your FUSE setup.") || mountFailed("confuse: bad option") {
		t.Error("mountFailed")
	}
}
