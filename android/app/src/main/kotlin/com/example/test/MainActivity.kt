package com.example.test

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothServerSocket
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.PhoneStateListener
import android.telephony.SignalStrength
import android.telephony.TelephonyManager
import java.io.IOException
import java.util.UUID
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
	private val methodChannelName = "signal_watch/methods"
	private val eventChannelName = "signal_watch/updates"
	private val bluetoothServiceUuid =
		UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
	private val permissionRequestCode = 7284
	private val mainHandler = Handler(Looper.getMainLooper())
	private var permissionResult: MethodChannel.Result? = null
	private var eventSink: EventChannel.EventSink? = null
	private var telephonyManager: TelephonyManager? = null
	private var latestMobileDbm: Int? = null
	private var isListening = false
	private var bluetoothEventSink: EventChannel.EventSink? = null
	@Volatile private var bluetoothServerSocket: BluetoothServerSocket? = null
	@Volatile private var bluetoothSocket: BluetoothSocket? = null

	private val signalListener = object : PhoneStateListener() {
		override fun onSignalStrengthsChanged(signalStrength: SignalStrength) {
			super.onSignalStrengthsChanged(signalStrength)
			latestMobileDbm = readMobileDbm(signalStrength)
			publishSignal()
		}
	}

	private val publishTask = object : Runnable {
		override fun run() {
			publishSignal()
			if (isListening) mainHandler.postDelayed(this, 2000)
		}
	}

	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)
		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
			.setMethodCallHandler { call, result ->
				if (call.method != "requestPermission") {
					result.notImplemented()
				} else {
					requestPhonePermission(result)
				}
			}
		EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
			.setStreamHandler(object : EventChannel.StreamHandler {
				override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
					eventSink = events
					startMonitoring()
				}

				override fun onCancel(arguments: Any?) {
					stopMonitoring()
					eventSink = null
				}
			})
		MethodChannel(
			flutterEngine.dartExecutor.binaryMessenger,
			"signal_watch/bluetooth_server/methods",
		).setMethodCallHandler { call, result ->
			when (call.method) {
				"startBluetoothServer" -> startBluetoothServer(result)
				"sendBluetoothData" -> sendBluetoothData(call.argument<ByteArray>("bytes"), result)
				"stopBluetoothServer" -> {
					stopBluetoothServer()
					result.success(null)
				}
				else -> result.notImplemented()
			}
		}
		EventChannel(
			flutterEngine.dartExecutor.binaryMessenger,
			"signal_watch/bluetooth_server/receive",
		).setStreamHandler(object : EventChannel.StreamHandler {
			override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
				bluetoothEventSink = events
			}

			override fun onCancel(arguments: Any?) {
				bluetoothEventSink = null
			}
		})
	}

	private fun startBluetoothServer(result: MethodChannel.Result) {
		if (bluetoothSocket != null || bluetoothServerSocket != null) {
			result.error("already_started", "Bluetooth server is already active.", null)
			return
		}
		Thread {
			try {
				val adapter = BluetoothAdapter.getDefaultAdapter()
					?: throw IOException("Bluetooth is not available on this device.")
				if (!adapter.isEnabled) throw IOException("Enable Bluetooth and try again.")
				val server = adapter.listenUsingRfcommWithServiceRecord(
					"Signal Watch",
					bluetoothServiceUuid,
				)
				bluetoothServerSocket = server
				val socket = server.accept()
				bluetoothSocket = socket
				server.close()
				bluetoothServerSocket = null
				mainHandler.post { result.success(null) }
				readBluetoothData(socket)
			} catch (error: Exception) {
				bluetoothServerSocket?.close()
				bluetoothServerSocket = null
				mainHandler.post {
					result.error(
						"bluetooth_server_failed",
						error.message ?: "Could not accept a Bluetooth connection.",
						null,
					)
				}
			}
		}.start()
	}

	private fun readBluetoothData(socket: BluetoothSocket) {
		Thread {
			try {
				val input = socket.inputStream
				val buffer = ByteArray(1024)
				while (true) {
					val count = input.read(buffer)
					if (count < 0) break
					val bytes = buffer.copyOf(count)
					mainHandler.post { bluetoothEventSink?.success(bytes) }
				}
			} catch (error: IOException) {
				mainHandler.post {
					bluetoothEventSink?.error(
						"bluetooth_disconnected",
						error.message ?: "Bluetooth connection was closed.",
						null,
					)
				}
			} finally {
				try {
					socket.close()
				} catch (_: IOException) {
					// The socket may already have been closed by the peer.
				}
				bluetoothSocket = null
			}
		}.start()
	}

	private fun sendBluetoothData(bytes: ByteArray?, result: MethodChannel.Result) {
		if (bytes == null) {
			result.error("invalid_data", "Bluetooth data is missing.", null)
			return
		}
		try {
			val socket = bluetoothSocket
				?: throw IOException("Bluetooth is not connected.")
			socket.outputStream.write(bytes)
			socket.outputStream.flush()
			result.success(null)
		} catch (error: Exception) {
			result.error(
				"bluetooth_send_failed",
				error.message ?: "Could not send Bluetooth data.",
				null,
			)
		}
	}

	private fun stopBluetoothServer() {
		try {
			bluetoothServerSocket?.close()
		} catch (_: IOException) {
			// Closing an inactive server socket is harmless.
		}
		try {
			bluetoothSocket?.close()
		} catch (_: IOException) {
			// Closing an inactive Bluetooth socket is harmless.
		}
		bluetoothServerSocket = null
		bluetoothSocket = null
	}

	override fun onDestroy() {
		stopBluetoothServer()
		super.onDestroy()
	}

	private fun requestPhonePermission(result: MethodChannel.Result) {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
			checkSelfPermission(Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED
		) {
			result.success(true)
			return
		}
		if (permissionResult != null) {
			result.error("permission_in_progress", "Permission request is already active.", null)
			return
		}
		permissionResult = result
		requestPermissions(
			arrayOf(Manifest.permission.READ_PHONE_STATE),
			permissionRequestCode,
		)
	}

	override fun onRequestPermissionsResult(
		requestCode: Int,
		permissions: Array<out String>,
		grantResults: IntArray,
	) {
		super.onRequestPermissionsResult(requestCode, permissions, grantResults)
		if (requestCode == permissionRequestCode) {
			val granted = grantResults.isNotEmpty() &&
				grantResults[0] == PackageManager.PERMISSION_GRANTED
			permissionResult?.success(granted)
			permissionResult = null
		}
	}

	private fun startMonitoring() {
		if (isListening) return
		isListening = true
		if (hasPhonePermission()) {
			telephonyManager = getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
			@Suppress("DEPRECATION")
			telephonyManager?.listen(signalListener, PhoneStateListener.LISTEN_SIGNAL_STRENGTHS)
		}
		mainHandler.post(publishTask)
	}

	private fun stopMonitoring() {
		isListening = false
		mainHandler.removeCallbacks(publishTask)
		if (hasPhonePermission()) {
			@Suppress("DEPRECATION")
			telephonyManager?.listen(signalListener, PhoneStateListener.LISTEN_NONE)
		}
	}

	private fun publishSignal() {
		val connectivityManager = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
		val activeNetwork = connectivityManager.activeNetwork
		val capabilities = activeNetwork?.let(connectivityManager::getNetworkCapabilities)
		if (capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) {
			val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
			@Suppress("DEPRECATION")
			val rssi = wifiManager.connectionInfo.rssi
			val dbm = rssi.takeIf { it in -126..-1 }
			eventSink?.success(
				mapOf("source" to "wifi", "technology" to "Wi-Fi", "dbm" to dbm),
			)
			return
		}

		if (capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true) {
			if (!hasPhonePermission()) {
				eventSink?.success(
					mapOf(
						"source" to "unavailable",
						"technology" to "Permission required",
						"dbm" to null,
						"message" to "Grant phone permission to read mobile signal strength.",
					),
				)
				return
			}
			val manager = telephonyManager
				?: (getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager)
			val networkType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
				manager.dataNetworkType
			} else {
				@Suppress("DEPRECATION")
				manager.networkType
			}
			eventSink?.success(
				mapOf(
					"source" to "mobile",
					"technology" to technologyName(networkType),
					"dbm" to latestMobileDbm,
				),
			)
			return
		}

		eventSink?.success(
			mapOf("source" to "unavailable", "technology" to "No active network", "dbm" to null),
		)
	}

	private fun readMobileDbm(signal: SignalStrength): Int? {
		val value = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
			signal.cellSignalStrengths.firstOrNull()?.dbm
		} else {
			@Suppress("DEPRECATION")
			when {
				signal.gsmSignalStrength in 0..31 -> -113 + 2 * signal.gsmSignalStrength
				signal.cdmaDbm < 0 -> signal.cdmaDbm
				else -> null
			}
		}
		return value?.takeIf { it in -200..-1 }
	}

	private fun technologyName(type: Int): String = when (type) {
		TelephonyManager.NETWORK_TYPE_NR -> "5G"
		TelephonyManager.NETWORK_TYPE_LTE -> "4G LTE"
		TelephonyManager.NETWORK_TYPE_HSPA,
		TelephonyManager.NETWORK_TYPE_HSPAP,
		TelephonyManager.NETWORK_TYPE_HSUPA,
		TelephonyManager.NETWORK_TYPE_HSDPA,
		TelephonyManager.NETWORK_TYPE_UMTS,
		TelephonyManager.NETWORK_TYPE_EVDO_0,
		TelephonyManager.NETWORK_TYPE_EVDO_A,
		TelephonyManager.NETWORK_TYPE_EVDO_B,
		TelephonyManager.NETWORK_TYPE_EHRPD -> "3G"
		TelephonyManager.NETWORK_TYPE_GPRS,
		TelephonyManager.NETWORK_TYPE_EDGE,
		TelephonyManager.NETWORK_TYPE_CDMA,
		TelephonyManager.NETWORK_TYPE_1xRTT,
		TelephonyManager.NETWORK_TYPE_IDEN -> "2G"
		else -> "Mobile network"
	}

	private fun hasPhonePermission(): Boolean =
		Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
			checkSelfPermission(Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED
}
