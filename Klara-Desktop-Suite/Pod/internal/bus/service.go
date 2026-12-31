package bus

import (
	"context"
	"log"
	"reflect"
	"sync"

	"github.com/godbus/dbus/v5"
	"github.com/godbus/dbus/v5/introspect"
	"golang.org/x/sys/unix"
)

// Method is one method of a service. Run is a
// func(context.Context, arguments…) (results…, error).
type Method struct {
	Run any
	// Apps: AppImages may call it, too.
	Apps bool
}

// Service is one object with one interface; both are called like the name.
type Service struct {
	conn *dbus.Conn
	name string
	path dbus.ObjectPath
}

// NewService describes name (org.klara.X1, at /org/klara/X1). Signals are
// name → types of the arguments.
func NewService(ctx context.Context, conn *dbus.Conn, name string, path dbus.ObjectPath, methods map[string]Method, signals map[string][]string) (*Service, error) {
	s := &Service{conn: conn, name: name, path: path}
	table := map[string]any{}
	about := introspect.Interface{Name: name}
	for n, m := range methods {
		fn := s.wrap(ctx, n, m)
		table[n] = fn
		im := introspect.Method{Name: n}
		t := reflect.TypeOf(fn)
		for i := 1; i < t.NumIn(); i++ {
			im.Args = append(im.Args, introspect.Arg{Type: dbus.SignatureOfType(t.In(i)).String(), Direction: "in"})
		}
		for i := 0; i < t.NumOut()-1; i++ {
			im.Args = append(im.Args, introspect.Arg{Type: dbus.SignatureOfType(t.Out(i)).String(), Direction: "out"})
		}
		about.Methods = append(about.Methods, im)
	}
	for n, sig := range signals {
		is := introspect.Signal{Name: n}
		for _, a := range sig {
			is.Args = append(is.Args, introspect.Arg{Type: a, Direction: "out"})
		}
		about.Signals = append(about.Signals, is)
	}
	if err := conn.ExportMethodTable(table, path, name); err != nil {
		return nil, err
	}
	node := introspect.NewIntrospectable(&introspect.Node{Name: string(path), Interfaces: []introspect.Interface{introspect.IntrospectData, about}})
	return s, conn.Export(node, path, "org.freedesktop.DBus.Introspectable")
}

var (
	senderType = reflect.TypeFor[dbus.Sender]()
	failType   = reflect.TypeFor[*dbus.Error]()
	fdType     = reflect.TypeFor[dbus.UnixFD]()
)

// wrap checks who calls and turns errors into D-Bus errors.
func (s *Service) wrap(ctx context.Context, name string, m Method) any {
	run := reflect.ValueOf(m.Run)
	t := run.Type()
	in, out := []reflect.Type{senderType}, []reflect.Type{}
	for i := 1; i < t.NumIn(); i++ {
		in = append(in, t.In(i))
	}
	for i := 0; i < t.NumOut()-1; i++ {
		out = append(out, t.Out(i))
	}
	out = append(out, failType)
	return reflect.MakeFunc(reflect.FuncOf(in, out, false), func(args []reflect.Value) []reflect.Value {
		var err error
		if !m.Apps {
			err = s.allow(ctx, args[0].String())
		}
		if err != nil {
			log.Printf("%s refused: %v", name, err)
			for _, a := range args {
				if a.Type() == fdType {
					unix.Close(int(a.Int()))
				}
			}
			res := make([]reflect.Value, len(out))
			for i := range out {
				res[i] = reflect.Zero(out[i])
			}
			res[len(res)-1] = reflect.ValueOf(toDBus(err))
			return res
		}
		args[0] = reflect.ValueOf(ctx)
		res := run.Call(args)
		last := reflect.Zero(failType)
		if e, _ := res[len(res)-1].Interface().(error); e != nil {
			last = reflect.ValueOf(toDBus(e))
		}
		res[len(res)-1] = last
		return res
	}).Interface()
}

// allow refuses AppImages: they run in cgroups of their own, which they
// cannot leave. It fails closed.
func (s *Service) allow(ctx context.Context, sender string) error {
	var pid uint32
	if err := s.conn.BusObject().CallWithContext(ctx, "org.freedesktop.DBus.GetConnectionUnixProcessID", 0, sender).Store(&pid); err != nil {
		return Errorf("denied", "unknown caller")
	}
	return allowed(cgroupFile(pid))
}

func allowed(cgroup []byte, err error) error {
	if err != nil {
		return Errorf("denied", "unknown caller")
	}
	if pkg, _, is := ParseScope(string(cgroup)); is {
		return Errorf("denied", "%s may not do this", pkg)
	}
	return nil
}

// Run holds the name until ctx ends; owned is called once it is ours. If
// another process has it, this one waits to take over.
func (s *Service) Run(ctx context.Context, owned func()) error {
	ch := make(chan *dbus.Signal, 16)
	s.conn.Signal(ch)
	defer s.conn.RemoveSignal(ch)
	var once sync.Once
	got := func() {
		log.Printf("serving %s", s.name)
		if owned != nil {
			owned()
		}
	}
	r, err := s.conn.RequestName(s.name, 0)
	if err != nil {
		return err
	}
	if r == dbus.RequestNameReplyInQueue {
		log.Printf("%s is served by another process, waiting", s.name)
	} else {
		once.Do(got)
	}
	for {
		select {
		case <-ctx.Done():
			s.conn.ReleaseName(s.name)
			return nil
		case <-s.conn.Context().Done():
			return ErrClosed
		case m := <-ch:
			if m != nil && m.Name == "org.freedesktop.DBus.NameAcquired" && len(m.Body) == 1 && m.Body[0] == s.name {
				once.Do(got)
			}
		}
	}
}

// Emit sends a signal to whoever listens.
func (s *Service) Emit(signal string, args ...any) {
	if err := s.conn.Emit(s.path, s.name+"."+signal, args...); err != nil {
		log.Printf("signal %s: %v", signal, err)
	}
}

// Call calls a method of a Klara service; out are pointers to its results.
func Call(ctx context.Context, conn *dbus.Conn, name string, path dbus.ObjectPath, method string, args []any, out ...any) error {
	c := conn.Object(name, path).CallWithContext(ctx, name+"."+method, 0, args...)
	if c.Err != nil {
		return AsError(c.Err)
	}
	if len(out) == 0 {
		return nil
	}
	return c.Store(out...)
}
