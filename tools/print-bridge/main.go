// QuanCafe-In: app in nhỏ cho máy tính tiền Windows (chạy được trên Windows 7).
// Bản web của Quán Cafe gửi lệnh in (ESC/POS hoặc TSPL) tới http://127.0.0.1:17777,
// app này đẩy thẳng ra máy in USB đã cài driver, không hiện hộp thoại in.
//
// Build (Go 1.20 là bản cuối còn chạy trên Windows 7):
//   GOOS=windows GOARCH=386 go build -ldflags "-H=windowsgui -s -w" -o QuanCafe-In.exe
package main

import (
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"strings"
)

const addr = "127.0.0.1:17777"
const version = "1.0"

func main() {
	exe, _ := os.Executable()
	logPath := filepath.Join(filepath.Dir(exe), "QuanCafe-In.log")
	if f, err := os.OpenFile(logPath, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o644); err == nil {
		log.SetOutput(f)
	}
	http.HandleFunc("/", cors(handleInfo))
	http.HandleFunc("/printers", cors(handlePrinters))
	http.HandleFunc("/print", cors(handlePrint))
	log.Printf("QuanCafe-In %s dang chay tai http://%s", version, addr)
	if err := http.ListenAndServe(addr, nil); err != nil {
		// Thường là đã có 1 bản đang chạy rồi.
		log.Printf("Khong mo duoc cong %s: %v", addr, err)
		os.Exit(1)
	}
}

// Cho phép trang web (https) gọi vào máy này, kể cả Chrome/Supermium đòi
// "Private Network Access".
func cors(h http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type")
		w.Header().Set("Access-Control-Allow-Private-Network", "true")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		h(w, r)
	}
}

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(code)
	_ = json.NewEncoder(w).Encode(v)
}

func handleInfo(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, 200, map[string]any{"app": "QuanCafe-In", "version": version})
}

func handlePrinters(w http.ResponseWriter, r *http.Request) {
	list, err := listPrinters()
	if err != nil {
		writeJSON(w, 500, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, 200, map[string]any{"printers": list})
}

// POST /print?printer=<tên máy in>, thân là dữ liệu thô (ESC/POS hoặc TSPL).
func handlePrint(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, 405, map[string]any{"error": "dung POST"})
		return
	}
	name := strings.TrimSpace(r.URL.Query().Get("printer"))
	if name == "" {
		writeJSON(w, 400, map[string]any{"error": "thieu ten may in"})
		return
	}
	data, err := io.ReadAll(io.LimitReader(r.Body, 4<<20))
	if err != nil || len(data) == 0 {
		writeJSON(w, 400, map[string]any{"error": "khong co du lieu in"})
		return
	}
	if err := printRaw(name, data); err != nil {
		log.Printf("In loi (%s): %v", name, err)
		writeJSON(w, 500, map[string]any{"error": fmt.Sprintf("khong in duoc: %v", err)})
		return
	}
	log.Printf("Da in %d byte ra %s", len(data), name)
	writeJSON(w, 200, map[string]any{"ok": true})
}
