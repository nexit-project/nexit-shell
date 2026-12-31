package bus_test

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"

	"klara/pod/internal/bus"
	"klara/pod/internal/testbus"
)

const name, path = "org.klara.Test1", dbus.ObjectPath("/org/klara/Test1")

func serve(t *testing.T, ctx context.Context, addr, answer string) (owned chan bool, stop context.CancelFunc) {
	t.Helper()
	ctx, stop = context.WithCancel(ctx)
	s, err := bus.NewService(ctx, testbus.Connect(t, addr), name, path, map[string]bus.Method{
		"Who": {Apps: true, Run: func(context.Context) (string, error) { return answer, nil }},
		"Secret": {Run: func(_ context.Context, fd dbus.UnixFD) (int32, error) {
			p, err := bus.ReadSecret(fd)
			return int32(len(p)), err
		}},
		"Fail": {Run: func(context.Context) error {
			return &bus.Error{Code: "throttled", Message: "Later.", Detail: []byte(`{"retry_after":7}`)}
		}},
	}, map[string][]string{"Happened": {"s", "a{sv}"}})
	if err != nil {
		t.Fatal(err)
	}
	owned = make(chan bool, 1)
	go s.Run(ctx, func() { owned <- true })
	return owned, stop
}

func TestServiceOnTheBus(t *testing.T) {
	addr := testbus.Start(t)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	first, stop := serve(t, ctx, addr, "first")
	<-first
	second, _ := serve(t, ctx, addr, "second")
	c := testbus.Connect(t, addr)
	who := func() (s string) {
		if err := bus.Call(ctx, c, name, path, "Who", nil, &s); err != nil {
			t.Fatal(err)
		}
		return
	}
	if got := who(); got != "first" {
		t.Errorf("got %s", got)
	}

	fd, f, err := bus.Secret("s3cret")
	if err != nil {
		t.Fatal(err)
	}
	var n int32
	if err := bus.Call(ctx, c, name, path, "Secret", []any{fd}, &n); err != nil || n != 6 {
		t.Errorf("secret: %d %v", n, err)
	}
	f.Close()
	// A file is no pipe: nobody makes us read one.
	f, _ = os.Open("/etc/passwd")
	if err := bus.Call(ctx, c, name, path, "Secret", []any{dbus.UnixFD(f.Fd())}, &n); err == nil || bus.AsError(err).Code != "bad_request" {
		t.Errorf("file: %v", err)
	}
	f.Close()

	e := bus.AsError(bus.Call(ctx, c, name, path, "Fail", nil))
	if e.Code != "throttled" || e.Message != "Later." || string(e.Detail) != `{"retry_after":7}` {
		t.Errorf("%+v", e)
	}
	var xml string
	if err := c.Object(name, path).Call("org.freedesktop.DBus.Introspectable.Introspect", 0).Store(&xml); err != nil ||
		!strings.Contains(xml, `<signal name="Happened">`) || !strings.Contains(xml, `type="a{sv}"`) || !strings.Contains(xml, `type="h"`) {
		t.Errorf("%v\n%s", err, xml)
	}

	stop() // the one waiting takes over
	select {
	case <-second:
	case <-ctx.Done():
		t.Fatal("nobody took over")
	}
	if got := who(); got != "second" {
		t.Errorf("got %s", got)
	}
}

// An AppImage is known by its cgroup, so this needs a real one.
func TestAppsMayOnlyLook(t *testing.T) {
	if exec.Command("systemctl", "--user", "show-environment").Run() != nil {
		t.Skip("no systemd user session")
	}
	addr := testbus.Start(t)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	owned, _ := serve(t, ctx, addr, "x")
	<-owned
	call := func(method string) string {
		out, _ := exec.CommandContext(ctx, "systemd-run", "--user", "--scope", "--quiet", "--collect", "--unit=app-klara.pod-org.x-test-"+strings.ToLower(method)+"1.scope",
			"gdbus", "call", "--address", addr, "--dest", name, "--object-path", string(path), "--method", name+"."+method).CombinedOutput()
		return string(out)
	}
	if out := call("Who"); !strings.Contains(out, "('x',)") {
		t.Errorf("Who: %s", out)
	}
	if out := call("Fail"); !strings.Contains(out, "org.klara.Error.denied") {
		t.Errorf("Fail: %s", out)
	}
}

func TestValues(t *testing.T) {
	type inner struct {
		N int `json:"n"`
	}
	type outer struct {
		S    string   `json:"s"`
		F    float64  `json:"f"`
		B    bool     `json:"b"`
		None *int     `json:"none"`
		L    []string `json:"l"`
		I    []inner  `json:"i"`
		M    inner    `json:"m"`
	}
	in := outer{"x", 1.5, true, nil, []string{"a"}, []inner{{1}, {2}}, inner{3}}
	d := bus.Dict(in)
	if _, there := d["none"]; there || d["i"].Signature().String() != "aa{sv}" || d["m"].Signature().String() != "a{sv}" {
		t.Errorf("%v", d)
	}
	var out outer
	if err := bus.Decode(d, &out); err != nil || !reflect.DeepEqual(in, out) {
		t.Errorf("%v %+v", err, out)
	}
	if err := bus.Decode(map[string]dbus.Variant{"s": dbus.MakeVariant(1)}, &out); bus.AsError(err).Code != "bad_request" {
		t.Error(err)
	}
	if e := bus.AsError(errors.New("x")); e.Code != "internal" {
		t.Error(e)
	}
}

func TestParseScope(t *testing.T) {
	pkg, inst, ok := bus.ParseScope("0::/user.slice/user@1000.service/app.slice/app-klara.pod-org.x-paint-0a1b.scope/child\n")
	if !ok || pkg != "org.x-paint" || inst != "0a1b" {
		t.Error(pkg, inst, ok)
	}
	if _, _, ok := bus.ParseScope("0::/user.slice/app-firefox-1.scope"); ok {
		t.Error("not ours")
	}
}
