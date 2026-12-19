package com.example.smart_kasir

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Base64
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val qrisChannelName = "com.ryustudio.smartkasir/qris_bridge"
    private val btChannelName = "com.ryustudio.smartkasir/bt_printer"
    private val mainHandler = Handler(Looper.getMainLooper())
    private val btExecutor = Executors.newSingleThreadExecutor()

    private val sppUuid: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    private val btPermissionRequestCode = 9101

    private var btSocket: BluetoothSocket? = null
    private var connectedDeviceName: String = ""
    private var connectedDeviceAddress: String = ""
    private var pendingPairedDevicesResult: MethodChannel.Result? = null

    private fun getBluetoothAdapter(): BluetoothAdapter? {
        val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return manager?.adapter ?: BluetoothAdapter.getDefaultAdapter()
    }

    private fun hasBluetoothConnectPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.BLUETOOTH_CONNECT
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    @SuppressLint("MissingPermission")
    private fun returnPairedDevices(result: MethodChannel.Result) {
        try {
            val adapter = getBluetoothAdapter()
            if (adapter == null) {
                result.success(mapOf("ok" to false, "error" to "Perangkat ini tidak memiliki Bluetooth."))
                return
            }
            if (!adapter.isEnabled) {
                result.success(mapOf("ok" to false, "error" to "Bluetooth HP sedang mati. Nyalakan Bluetooth terlebih dahulu."))
                return
            }
            val bonded = adapter.bondedDevices ?: emptySet()
            val list = bonded.map { dev ->
                mapOf(
                    "name" to (dev.name ?: "Perangkat Bluetooth"),
                    "address" to dev.address
                )
            }.sortedBy { it["name"] ?: "" }
            result.success(mapOf("ok" to true, "devices" to list))
        } catch (e: SecurityException) {
            result.success(mapOf("ok" to false, "error" to "Izin Bluetooth belum diberikan. Silakan izinkan akses Perangkat Terdekat."))
        } catch (e: Exception) {
            result.success(mapOf("ok" to false, "error" to "Gagal membaca daftar Bluetooth: ${e.message}"))
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectSocketToDevice(device: BluetoothDevice): BluetoothSocket {
        try {
            getBluetoothAdapter()?.cancelDiscovery()
        } catch (_: Exception) {}

        // 1. Coba koneksi SPP standar
        try {
            val s = device.createRfcommSocketToServiceRecord(sppUuid)
            s.connect()
            return s
        } catch (_: Exception) {}

        // 2. Fallback Insecure RFCOMM (sangat ampuh untuk printer thermal RPP02N / Eppos / Panda / MPT-II)
        try {
            val s = device.createInsecureRfcommSocketToServiceRecord(sppUuid)
            s.connect()
            return s
        } catch (_: Exception) {}

        // 3. Fallback Reflection Channel 1 untuk chipset Android tertentu
        val method = device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
        val fallbackSocket = method.invoke(device, 1) as BluetoothSocket
        fallbackSocket.connect()
        return fallbackSocket
    }

    private fun closeCurrentSocket() {
        try {
            btSocket?.close()
        } catch (_: Exception) {}
        btSocket = null
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == btPermissionRequestCode) {
            val pending = pendingPairedDevicesResult
            pendingPairedDevicesResult = null
            if (pending != null) {
                if (hasBluetoothConnectPermission()) {
                    returnPairedDevices(pending)
                } else {
                    pending.success(
                        mapOf(
                            "ok" to false,
                            "error" to "Izin Bluetooth ditolak. Buka Pengaturan HP -> Aplikasi -> Smart Kasir -> Izin -> Perangkat Terdekat."
                        )
                    )
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. Channel QRIS Notification Listener (sudah ada)
        val qrisChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, qrisChannelName)
        qrisChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationAccessGranted" -> {
                    val flat = Settings.Secure.getString(
                        contentResolver,
                        "enabled_notification_listeners"
                    ) ?: ""
                    result.success(flat.contains(packageName))
                }
                "openNotificationSettings" -> {
                    val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        QrisNotificationListener.onPaymentNotification = { payload ->
            mainHandler.post {
                qrisChannel.invokeMethod("onQrisNotification", payload)
            }
        }

        // 2. Channel Printer Thermal Bluetooth Classic (SPP - RPP02N, Eppos, Panda, VSC, MPT-II, dll)
        val btChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, btChannelName)
        btChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPairedDevices" -> {
                    if (!hasBluetoothConnectPermission() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        pendingPairedDevicesResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(
                                Manifest.permission.BLUETOOTH_CONNECT,
                                Manifest.permission.BLUETOOTH_SCAN
                            ),
                            btPermissionRequestCode
                        )
                    } else {
                        returnPairedDevices(result)
                    }
                }

                "connectDevice" -> {
                    val address = call.argument<String>("address") ?: ""
                    val nameArg = call.argument<String>("name") ?: "Printer Thermal"
                    if (address.isEmpty()) {
                        result.success(mapOf("ok" to false, "error" to "Alamat MAC printer kosong."))
                        return@setMethodCallHandler
                    }
                    if (!hasBluetoothConnectPermission()) {
                        result.success(mapOf("ok" to false, "error" to "Izin Bluetooth belum diaktifkan."))
                        return@setMethodCallHandler
                    }

                    btExecutor.execute {
                        try {
                            val adapter = getBluetoothAdapter()
                            if (adapter == null || !adapter.isEnabled) {
                                mainHandler.post {
                                    result.success(mapOf("ok" to false, "error" to "Nyalakan Bluetooth HP terlebih dahulu."))
                                }
                                return@execute
                            }
                            closeCurrentSocket()
                            val device = adapter.getRemoteDevice(address)
                            val socket = connectSocketToDevice(device)
                            btSocket = socket
                            connectedDeviceAddress = address
                            connectedDeviceName = device.name ?: nameArg

                            mainHandler.post {
                                result.success(
                                    mapOf(
                                        "ok" to true,
                                        "name" to connectedDeviceName,
                                        "address" to connectedDeviceAddress
                                    )
                                )
                            }
                        } catch (e: Exception) {
                            closeCurrentSocket()
                            mainHandler.post {
                                result.success(
                                    mapOf(
                                        "ok" to false,
                                        "error" to "Gagal tersambung ke $nameArg. Pastikan printer menyala & tidak sedang dipakai HP lain."
                                    )
                                )
                            }
                        }
                    }
                }

                "printBytes" -> {
                    val base64Str = call.argument<String>("base64") ?: ""
                    if (base64Str.isEmpty()) {
                        result.success(mapOf("ok" to false, "error" to "Data struk kosong."))
                        return@setMethodCallHandler
                    }

                    btExecutor.execute {
                        try {
                            val data = Base64.decode(base64Str, Base64.DEFAULT)

                            // Auto-reconnect 1x jika socket sempat tidur/putus
                            if (btSocket == null || btSocket?.isConnected != true) {
                                if (connectedDeviceAddress.isNotEmpty() && hasBluetoothConnectPermission()) {
                                    val adapter = getBluetoothAdapter()
                                    if (adapter != null && adapter.isEnabled) {
                                        val dev = adapter.getRemoteDevice(connectedDeviceAddress)
                                        btSocket = connectSocketToDevice(dev)
                                    }
                                }
                            }

                            val socket = btSocket
                            if (socket == null || !socket.isConnected) {
                                mainHandler.post {
                                    result.success(mapOf("ok" to false, "error" to "Printer Bluetooth belum terhubung."))
                                }
                                return@execute
                            }

                            val out = socket.outputStream
                            val chunkSize = 512
                            var offset = 0
                            while (offset < data.size) {
                                val len = minOf(chunkSize, data.size - offset)
                                out.write(data, offset, len)
                                out.flush()
                                offset += len
                                if (offset < data.size) {
                                    Thread.sleep(18)
                                }
                            }
                            mainHandler.post {
                                result.success(mapOf("ok" to true))
                            }
                        } catch (e: IOException) {
                            // Coba reconnect 1 kali lalu kirim ulang
                            try {
                                closeCurrentSocket()
                                val adapter = getBluetoothAdapter()
                                if (connectedDeviceAddress.isNotEmpty() && adapter != null && adapter.isEnabled) {
                                    val dev = adapter.getRemoteDevice(connectedDeviceAddress)
                                    val retrySocket = connectSocketToDevice(dev)
                                    btSocket = retrySocket
                                    val data = Base64.decode(base64Str, Base64.DEFAULT)
                                    retrySocket.outputStream.write(data)
                                    retrySocket.outputStream.flush()
                                    mainHandler.post { result.success(mapOf("ok" to true)) }
                                    return@execute
                                }
                            } catch (_: Exception) {
                                closeCurrentSocket()
                            }
                            mainHandler.post {
                                result.success(
                                    mapOf(
                                        "ok" to false,
                                        "error" to "Gagal mencetak ke printer ($connectedDeviceName). Pastikan printer menyala & kertas terpasang."
                                    )
                                )
                            }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.success(mapOf("ok" to false, "error" to "Gagal cetak: ${e.message}"))
                            }
                        }
                    }
                }

                "disconnect" -> {
                    btExecutor.execute {
                        closeCurrentSocket()
                        connectedDeviceName = ""
                        connectedDeviceAddress = ""
                        mainHandler.post { result.success(true) }
                    }
                }

                "openBluetoothSettings" -> {
                    val intent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS)
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        closeCurrentSocket()
        super.onDestroy()
    }
}
