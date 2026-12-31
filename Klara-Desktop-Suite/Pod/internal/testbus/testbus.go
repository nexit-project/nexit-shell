// Package testbus starts private message buses for tests: the real session
// and system are never touched.
package testbus

import (
	"bufio"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/godbus/dbus/v5"
)

// As that of a session, but without its services: an installed Klara would be
// started in place of what is tested.
const config = `<busconfig>
<type>session</type>
<listen>unix:path=/dev/null</listen>
<auth>EXTERNAL</auth>
<policy context="default">
<allow send_destination="*" eavesdrop="true"/>
<allow eavesdrop="true"/>
<allow own="*"/>
</policy>
</busconfig>`

// Start returns the address of a new bus.
func Start(t *testing.T) string {
	t.Helper()
	if _, err := exec.LookPath("dbus-daemon"); err != nil {
		t.Skip("dbus-daemon is not installed")
	}
	dir := t.TempDir()
	conf := filepath.Join(dir, "bus.conf")
	if err := os.WriteFile(conf, []byte(config), 0o600); err != nil {
		t.Fatal(err)
	}
	cmd := exec.Command("dbus-daemon", "--config-file="+conf, "--nofork", "--print-address", "--address=unix:path="+dir+"/bus")
	out, _ := cmd.StdoutPipe()
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { cmd.Process.Kill(); cmd.Wait() })
	line, err := bufio.NewReader(out).ReadString('\n')
	if err != nil {
		t.Fatal(err)
	}
	return strings.TrimSpace(line)
}

func Connect(t *testing.T, addr string) *dbus.Conn {
	t.Helper()
	c, err := dbus.Connect(addr)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.Close() })
	return c
}

// Signals delivers what the service name says from now on.
func Signals(t *testing.T, c *dbus.Conn, name string) <-chan *dbus.Signal {
	t.Helper()
	ch := make(chan *dbus.Signal, 64)
	c.Signal(ch)
	if err := c.AddMatchSignal(dbus.WithMatchInterface(name)); err != nil {
		t.Fatal(err)
	}
	return ch
}
