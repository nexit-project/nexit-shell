//go:build !linux

package launcher

import "golang.org/x/sys/unix"

// AppImages are programs for Linux and each lives in a cgroup of systemd.
// Without them Launch refuses, so the rest here has nothing to look after.
const supported = false

func cgroupOf(int) string                { return "" }
func cgroupPids(string) []int            { return nil }
func cgroupPopulated(string) bool        { return false }
func waitCgroupEmpty(string)             {}
func servesFuse(int) bool                { return false }
func signalPid(int, string, unix.Signal) {}
func killCgroup(string)                  {}
func waitPid(int)                        {}
func cleanDeadMounts()                   {}
