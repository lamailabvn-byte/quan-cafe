{{flutter_js}}
{{flutter_build_config}}

// Bản 1.23: không dùng service worker cũ của Flutter (đã bỏ), app tự đăng ký qc_sw.js
// trong index.html để lưu sẵn trang trên máy. Bộ vẽ giao diện lấy tại server mình.
_flutter.loader.load({
  config: { canvasKitBaseUrl: "canvaskit/" },
});
