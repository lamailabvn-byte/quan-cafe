//go:build !windows

package main

import "errors"

// Bản chạy thử trên máy không phải Windows: không có máy in.
func listPrinters() ([]string, error) { return []string{}, nil }

func printRaw(name string, data []byte) error {
	return errors.New("chi in duoc tren Windows")
}
