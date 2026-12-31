package main

import (
	"log"
	"os"
	"unsafe"

	"golang.org/x/sys/unix"
)

// Passwords pass through: no core dumps, no ptrace by other processes.
func hide() {
	const pPID, procTraceCtl = 0, 7 // <sys/wait.h>, <sys/procctl.h>
	off := int32(2)                 // PROC_TRACE_CTL_DISABLE
	if _, _, e := unix.Syscall6(unix.SYS_PROCCTL, pPID, uintptr(os.Getpid()), procTraceCtl, uintptr(unsafe.Pointer(&off)), 0, 0); e != 0 {
		log.Printf("procctl: %v", e)
	}
}
