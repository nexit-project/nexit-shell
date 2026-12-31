// podctl talks to appd from a terminal.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"text/tabwriter"
	"time"

	"github.com/godbus/dbus/v5"

	"klara/pod/internal/bus"
	"klara/pod/internal/orchestrator"
)

const usage = `podctl — AppImage apps of Klara

  podctl list                              installed apps
  podctl ps                                running instances
  podctl install [-replace] <file>         copy an AppImage into ~/Applications
  podctl launch [-uri U] [-wayland W] [-mem MB] [-cpu WEIGHT] <package> [-- args…]
  podctl stop [-force] <package> [instance]
  podctl uninstall [-force] <package>
  podctl watch                             print events as they happen`

type app struct {
	PackageID string `json:"package_id"`
	Name      string `json:"name"`
	Version   string `json:"version"`
	FilePath  string `json:"file_path"`
	Instances []struct {
		ID     string `json:"instance_id"`
		PID    int    `json:"pid"`
		Mode   string `json:"mode"`
		Cgroup string `json:"cgroup"`
	} `json:"instances"`
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "podctl:", err)
		os.Exit(1)
	}
}

func run(args []string) error {
	if len(args) == 0 {
		return errors.New("no command\n" + usage)
	}
	cmd := args[0]
	fs := flag.NewFlagSet(cmd, flag.ExitOnError)
	fs.Usage = func() { fmt.Fprintln(os.Stderr, usage) }
	replace := fs.Bool("replace", false, "")
	force := fs.Bool("force", false, "")
	uri := fs.String("uri", "", "")
	wayland := fs.String("wayland", os.Getenv("WAYLAND_DISPLAY"), "")
	mem := fs.Int("mem", 0, "")
	cpu := fs.Int("cpu", 0, "")
	fs.Parse(args[1:])
	rest := fs.Args()
	need := func(n int) error {
		if len(rest) < n {
			return errors.New("missing argument\n" + usage)
		}
		return nil
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		return fmt.Errorf("there is no session bus: %w", err)
	}
	defer conn.Close()
	ask := func(method string, args []any, out ...any) error {
		ctx, cancel := context.WithTimeout(ctx, 2*time.Minute)
		defer cancel()
		return bus.Call(ctx, conn, orchestrator.Name, orchestrator.Path, method, args, out...)
	}

	switch cmd {
	case "list", "ps":
		var list []map[string]dbus.Variant
		if err := ask("List", nil, &list); err != nil {
			return err
		}
		var apps []app
		if err := bus.Decode(list, &apps); err != nil {
			return err
		}
		w := tabwriter.NewWriter(os.Stdout, 0, 0, 2, ' ', 0)
		defer w.Flush()
		if cmd == "list" {
			fmt.Fprintln(w, "PACKAGE\tNAME\tVERSION\tRUNNING\tFILE")
		} else {
			fmt.Fprintln(w, "PACKAGE\tINSTANCE\tPID\tMODE\tCGROUP")
		}
		for _, a := range apps {
			if cmd == "list" {
				fmt.Fprintf(w, "%s\t%s\t%s\t%d\t%s\n", a.PackageID, a.Name, a.Version, len(a.Instances), a.FilePath)
				continue
			}
			for _, i := range a.Instances {
				fmt.Fprintf(w, "%s\t%s\t%d\t%s\t%s\n", a.PackageID, i.ID, i.PID, i.Mode, i.Cgroup)
			}
		}
		return nil
	case "install":
		if err := need(1); err != nil {
			return err
		}
		path, err := filepath.Abs(rest[0])
		if err != nil {
			return err
		}
		var r map[string]dbus.Variant
		if err := ask("Install", []any{path, *replace}, &r); err != nil {
			return err
		}
		var a app
		if err := bus.Decode(r, &a); err != nil {
			return err
		}
		fmt.Printf("%s %s installed as %s\n", a.Name, a.Version, a.PackageID)
		return nil
	case "launch":
		if err := need(1); err != nil {
			return err
		}
		extra := rest[1:]
		if len(extra) > 0 && extra[0] == "--" {
			extra = extra[1:]
		}
		var instance, cgroup string
		if err := ask("Launch", []any{rest[0], bus.Dict(map[string]any{"args": extra, "uri": *uri,
			"wayland_display": *wayland, "limits": map[string]int{"memory_max_mb": *mem, "cpu_weight": *cpu}})}, &instance, &cgroup); err != nil {
			return err
		}
		fmt.Println(instance, cgroup)
		return nil
	case "stop":
		if err := need(1); err != nil {
			return err
		}
		return ask("Stop", []any{rest[0], strings.Join(rest[1:], ""), *force})
	case "uninstall":
		if err := need(1); err != nil {
			return err
		}
		return ask("Uninstall", []any{rest[0], *force})
	case "watch":
		seen := make(chan *dbus.Signal, 64)
		conn.Signal(seen)
		if err := conn.AddMatchSignal(dbus.WithMatchSender(orchestrator.Name), dbus.WithMatchInterface(orchestrator.Name)); err != nil {
			return err
		}
		for {
			select {
			case <-ctx.Done():
				return nil
			case <-conn.Context().Done():
				return bus.ErrClosed
			case m := <-seen:
				if name, ours := strings.CutPrefix(m.Name, orchestrator.Name+"."); ours {
					fmt.Printf("%s %-16s %v\n", time.Now().Format("15:04:05.000"), name, m.Body)
				}
			}
		}
	}
	return errors.New("unknown command " + cmd + "\n" + usage)
}
