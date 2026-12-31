//go:build !linux

package bus

// Pod starts no AppImages here (see launcher), so no caller is one.
func cgroupFile(uint32) ([]byte, error) { return nil, nil }
