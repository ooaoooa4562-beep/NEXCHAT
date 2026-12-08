package com.nexchat.nexchat

import android.content.*
import android.net.*
import android.os.PowerManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/** Observe the default route without polling radios or reading network identifiers. */
internal class NetworkEvents(private val context: Context) : EventChannel.StreamHandler {
    private val connectivity = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) = publish()
        override fun onLost(network: Network) = publish()
        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = publish()
    }
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = publish()
    }
    private fun publish() {
        main.post {
            val active = connectivity.activeNetwork
            val caps = connectivity.getNetworkCapabilities(active)
            val route = when {
                caps == null -> "offline"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "VPN"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "Мобильная сеть"
                else -> "Другая сеть"
            }
            sink?.success(mapOf("route" to route, "generation" to active?.networkHandle,
                "saver" to power.isPowerSaveMode, "metered" to connectivity.isActiveNetworkMetered))
        }
    }
    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        connectivity.registerDefaultNetworkCallback(callback)
        context.registerReceiver(receiver, IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED))
        publish()
    }
    override fun onCancel(arguments: Any?) {
        if (sink == null) return
        sink = null
        connectivity.unregisterNetworkCallback(callback)
        context.unregisterReceiver(receiver)
    }
}
