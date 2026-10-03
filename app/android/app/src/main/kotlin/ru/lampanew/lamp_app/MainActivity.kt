package ru.lampanew.lamp_app

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Подключение телефона к точке доступа лампы ("LedLamp 1") для первой настройки Wi-Fi.
 * Сеть лампы без интернета, поэтому Android сам на неё не переключается: приложение запрашивает её
 * через системный диалог и привязывает к ней свои соединения. После настройки привязка снимается.
 */
class MainActivity : FlutterActivity() {
    private var callback: ConnectivityManager.NetworkCallback? = null

    private val connectivity: ConnectivityManager
        get() = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lamp/wifi").setMethodCallHandler { call, result ->
            when (call.method) {
                "connect" -> connect(call.argument<String>("ssid")!!, call.argument<String>("password")!!, result)
                "bindCurrentWifi" -> result.success(bindCurrentWifi())
                "release" -> {
                    releaseLampNetwork()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun connect(ssid: String, password: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            // до Android 10 нельзя запросить сеть из приложения: пользователь подключается в настройках, мы только привязываемся
            result.success(if (bindCurrentWifi()) "bound" else "manual")
            return
        }
        releaseLampNetwork()
        val specifier = WifiNetworkSpecifier.Builder().setSsid(ssid).setWpa2Passphrase(password).build()
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specifier)
            .build()
        var answered = false
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                connectivity.bindProcessToNetwork(network)
                if (!answered) {
                    answered = true
                    runOnUiThread { result.success("connected") }
                }
            }

            override fun onUnavailable() {
                if (!answered) {
                    answered = true
                    runOnUiThread { result.success("unavailable") }
                }
            }

            override fun onLost(network: Network) {
                connectivity.bindProcessToNetwork(null)
            }
        }
        callback = cb
        connectivity.requestNetwork(request, cb, 60_000)
    }

    @Suppress("DEPRECATION")
    private fun bindCurrentWifi(): Boolean {
        val wifi = connectivity.allNetworks.firstOrNull {
            connectivity.getNetworkCapabilities(it)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        } ?: return false
        return connectivity.bindProcessToNetwork(wifi)
    }

    private fun releaseLampNetwork() {
        connectivity.bindProcessToNetwork(null)
        callback?.let {
            try {
                connectivity.unregisterNetworkCallback(it)
            } catch (_: Exception) {
            }
        }
        callback = null
    }

    override fun onDestroy() {
        releaseLampNetwork()
        super.onDestroy()
    }
}
