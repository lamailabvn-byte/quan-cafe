package vn.quancafe.quan_cafe

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.net.Uri
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** In hóa đơn qua máy in USB cắm vào máy Android bằng cáp OTG (gửi thẳng lệnh ESC/POS). */
class MainActivity : FlutterActivity() {
    private val channelName = "quan_cafe/usb_printer"
    private val permissionAction = "vn.quancafe.USB_PERMISSION"
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private val usb: UsbManager get() = getSystemService(Context.USB_SERVICE) as UsbManager

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "list" -> result.success(listPrinters())
                "print" -> {
                    val key = call.argument<String>("key")
                    val data = call.argument<ByteArray>("data")
                    if (key == null || data == null) {
                        result.error("ARGS", "Thiếu máy in hoặc dữ liệu", null)
                    } else {
                        printTo(key, data, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
        // Tự cập nhật: mở màn hình cài APK vừa tải (cài đè, cùng khóa ký nên giữ dữ liệu).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "quan_cafe/updater").setMethodCallHandler { call, result ->
            if (call.method != "install") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            if (path == null) {
                result.error("ARGS", "Thiếu file", null)
                return@setMethodCallHandler
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                    // Lần đầu: Android bắt bật "Cho phép cài ứng dụng từ nguồn này".
                    startActivity(
                        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                    )
                    result.error("PERMISSION", "Bật 'Cho phép cài từ nguồn này' cho Coffee Yến Lan rồi bấm Cập nhật lại", null)
                    return@setMethodCallHandler
                }
                val uri = FileProvider.getUriForFile(this, "$packageName.updates", File(path))
                val intent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                result.success(true)
            } catch (e: Exception) {
                result.error("INSTALL", e.message, null)
            }
        }
    }

    private fun keyOf(d: UsbDevice) = "${d.vendorId}:${d.productId}"

    /** Thiết bị USB có cổng ghi dữ liệu (bulk OUT) - máy in nhiệt đều có. */
    private fun outEndpoint(d: UsbDevice): Pair<UsbInterface, UsbEndpoint>? {
        var fallback: Pair<UsbInterface, UsbEndpoint>? = null
        for (i in 0 until d.interfaceCount) {
            val itf = d.getInterface(i)
            for (e in 0 until itf.endpointCount) {
                val ep = itf.getEndpoint(e)
                if (ep.type == UsbConstants.USB_ENDPOINT_XFER_BULK && ep.direction == UsbConstants.USB_DIR_OUT) {
                    if (itf.interfaceClass == UsbConstants.USB_CLASS_PRINTER) return itf to ep
                    if (fallback == null) fallback = itf to ep
                }
            }
        }
        return fallback
    }

    private fun listPrinters(): List<Map<String, Any?>> =
        usb.deviceList.values.filter { outEndpoint(it) != null }.map { d ->
            val printerClass = (0 until d.interfaceCount).any {
                d.getInterface(it).interfaceClass == UsbConstants.USB_CLASS_PRINTER
            }
            mapOf(
                "key" to keyOf(d),
                "name" to listOfNotNull(d.manufacturerName, d.productName).joinToString(" ")
                    .ifBlank { "Thiết bị USB ${keyOf(d)}" },
                "isPrinter" to printerClass,
            )
        }

    private fun printTo(key: String, data: ByteArray, result: MethodChannel.Result) {
        val device = usb.deviceList.values.firstOrNull { keyOf(it) == key }
        if (device == null) {
            result.error("NOT_FOUND", "Không thấy máy in. Kiểm tra cáp OTG và nguồn máy in.", null)
            return
        }
        if (usb.hasPermission(device)) {
            send(device, data, result)
            return
        }
        // Lần đầu: Android hỏi "Cho phép Coffee Yến Lan truy cập thiết bị USB?"
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context, intent: Intent) {
                if (intent.action != permissionAction) return
                unregisterReceiver(this)
                if (intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)) {
                    send(device, data, result)
                } else {
                    result.error("DENIED", "Chưa cho phép app dùng máy in USB", null)
                }
            }
        }
        val filter = IntentFilter(permissionAction)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(receiver, filter)
        }
        val flags = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        val intent = Intent(permissionAction).setPackage(packageName)
        usb.requestPermission(device, PendingIntent.getBroadcast(this, 0, intent, flags))
    }

    private fun send(device: UsbDevice, data: ByteArray, result: MethodChannel.Result) {
        io.execute {
            val error = try {
                val (itf, ep) = outEndpoint(device) ?: throw IllegalStateException("Thiết bị không phải máy in")
                val conn = usb.openDevice(device) ?: throw IllegalStateException("Không mở được máy in")
                try {
                    if (!conn.claimInterface(itf, true)) throw IllegalStateException("Máy in đang bận")
                    var offset = 0
                    val chunk = 4096
                    while (offset < data.size) {
                        val len = minOf(chunk, data.size - offset)
                        val sent = conn.bulkTransfer(ep, data, offset, len, 5000)
                        if (sent <= 0) throw IllegalStateException("Gửi dữ liệu tới máy in bị lỗi")
                        offset += sent
                    }
                    conn.releaseInterface(itf)
                } finally {
                    conn.close()
                }
                null
            } catch (e: Exception) {
                e.message ?: "Lỗi in"
            }
            main.post {
                if (error == null) result.success(true) else result.error("PRINT", error, null)
            }
        }
    }
}
