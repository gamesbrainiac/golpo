package me.nafiulis.golpo

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.InetAddress

/**
 * The phone's own address on Wi-Fi, which the Cast file server binds to (add-playback tasks 7.10 and
 * 7.24). Channel `me.nafiulis.golpo/local_network`:
 *
 * - `watch`: answers the address as text, or null without Wi-Fi, and from then on sends `address`
 *   (the text or null) after each change.
 *
 * Nothing is watched before the first `watch`, which the "Play on" picker causes. It needs only
 * ACCESS_NETWORK_STATE and no activity.
 */
class LocalNetworkChannel private constructor(
    private val connectivity: ConnectivityManager?,
    private val channel: MethodChannel,
) : MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private val networks = LocalNetworks<Network> { channel.invokeMethod("address", it) }
    private var callback: ConnectivityManager.NetworkCallback? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "watch") return result.notImplemented()
        watch()
        result.success(networks.address)
    }

    @Suppress("DEPRECATION")
    private fun watch() {
        val manager = connectivity ?: return
        if (callback != null) return
        val watcher = object : ConnectivityManager.NetworkCallback() {
            override fun onLinkPropertiesChanged(network: Network, link: LinkProperties) =
                networks.changed(network, link.hosts())

            override fun onLost(network: Network) = networks.lost(network)
        }
        try {
            manager.registerNetworkCallback(
                NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                    // Also a Wi-Fi without internet: the speaker is on it all the same.
                    .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .build(),
                watcher,
                main,
            )
            callback = watcher
            // The callback comes later; the first answer is needed now.
            for (network in manager.allNetworks) {
                val wifi = manager.getNetworkCapabilities(network)
                    ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
                val link = if (wifi) manager.getLinkProperties(network) else null
                if (link != null) networks.changed(network, link.hosts())
            }
        } catch (e: RuntimeException) {
            // Too many callbacks, or the service refused: no address is known, and Cast says so.
        }
    }

    private fun LinkProperties.hosts(): List<InetAddress> = linkAddresses.map { it.address }

    private fun close() {
        channel.setMethodCallHandler(null)
        callback?.let {
            try {
                connectivity?.unregisterNetworkCallback(it)
            } catch (e: IllegalArgumentException) {
                // It was not registered any more.
            }
        }
        callback = null
    }

    companion object {
        private const val CHANNEL = "me.nafiulis.golpo/local_network"
        private val engines = HashMap<BinaryMessenger, LocalNetworkChannel>()

        fun register(messenger: BinaryMessenger, context: Context) {
            val channel = MethodChannel(messenger, CHANNEL)
            val network = LocalNetworkChannel(context.getSystemService(ConnectivityManager::class.java), channel)
            channel.setMethodCallHandler(network)
            synchronized(engines) { engines.put(messenger, network) }?.close()
        }

        /** The Flutter engine of [messenger] is gone. */
        fun unregister(messenger: BinaryMessenger) {
            synchronized(engines) { engines.remove(messenger) }?.close()
        }
    }
}

/** The Wi-Fi networks the phone is on, and the one address it is reached at there. */
class LocalNetworks<N>(private val onChange: (String?) -> Unit) {
    private val addresses = LinkedHashMap<N, String>()

    /** The address now: of the network joined first, so a second one does not cut a session. */
    val address: String? get() = addresses.values.firstOrNull()

    fun changed(network: N, hosts: List<InetAddress>) = update {
        val best = localAddress(hosts)
        if (best == null) addresses.remove(network) else addresses[network] = best
    }

    fun lost(network: N) = update { addresses.remove(network) }

    private inline fun update(change: () -> Unit) {
        val before = address
        change()
        if (address != before) onChange(address)
    }

    companion object {
        /** The address a speaker on the same network can reach: a private IPv4 one, or null. */
        fun localAddress(hosts: List<InetAddress>): String? =
            hosts.firstOrNull { it is Inet4Address && it.isSiteLocalAddress }?.hostAddress
    }
}
