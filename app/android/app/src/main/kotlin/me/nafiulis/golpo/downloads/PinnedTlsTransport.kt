package me.nafiulis.golpo.downloads

import java.io.Closeable
import java.io.IOException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SNIHostName
import javax.net.ssl.SSLPeerUnverifiedException
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory

/**
 * The system resolver, bounded by [NativeTransferLimits.DNS_TIMEOUT_MS]
 * (`InetAddress.getAllByName` has no timeout of its own; a lookup that
 * takes longer is abandoned and counts as a network error).
 */
object SystemHostResolver : HostResolver {
    private val executor = Executors.newCachedThreadPool { r ->
        Thread(r, "golpo-transfer-dns").apply { isDaemon = true }
    }

    override fun lookup(host: String): List<InetAddress> {
        val future = executor.submit<Array<InetAddress>> { InetAddress.getAllByName(host) }
        return try {
            future.get(NativeTransferLimits.DNS_TIMEOUT_MS, TimeUnit.MILLISECONDS).toList()
        } catch (e: TimeoutException) {
            future.cancel(true)
            throw IOException("name lookup timed out")
        } catch (e: ExecutionException) {
            throw IOException("name lookup failed")
        } catch (e: InterruptedException) {
            future.cancel(true)
            Thread.currentThread().interrupt()
            throw IOException("name lookup interrupted")
        }
    }
}

/**
 * The production [HopTransport]: a plain socket to a vetted address (an
 * [InetSocketAddress] built from the address itself, so nothing resolves
 * the name again), then TLS layered on it for the checked host name (SNI
 * and certificate host name both [host]). Trust is the platform default
 * `SSLSocketFactory`: the system CAs under the app's network security
 * configuration, which adds no user or custom CA in release builds (a
 * development debug build adds the development CA through its
 * `<debug-overrides>`, src/debug/res/xml; task 4.19). A certificate that does
 * not match [host] fails as [SSLPeerUnverifiedException] (an `SSLException`:
 * the transfer fails as an unsafe link). No proxy is ever used.
 */
object PinnedTlsTransport : HopTransport {
    override fun exchange(
        host: String,
        addresses: List<InetAddress>,
        head: RequestHead,
        onOpen: (Closeable) -> Unit,
    ): HttpResponse {
        var plain: Socket? = null
        var lastError: IOException? = null
        for (address in addresses) {
            val socket = Socket(java.net.Proxy.NO_PROXY)
            onOpen(socket)
            try {
                socket.connect(
                    InetSocketAddress(address, NativeTransferLimits.HTTPS_PORT),
                    NativeTransferLimits.CONNECT_TIMEOUT_MS,
                )
                plain = socket
                break
            } catch (e: IOException) {
                lastError = e
                TransferLog.i(
                    "connect to $host over ${if (address is java.net.Inet6Address) "IPv6" else "IPv4"} failed: " +
                        TransferLog.describe(e),
                )
                try {
                    socket.close()
                } catch (ignored: IOException) {
                }
            }
        }
        val connected = plain ?: throw IOException("could not connect", lastError)
        connected.soTimeout = NativeTransferLimits.IDLE_TIMEOUT_MS
        val factory = SSLSocketFactory.getDefault() as SSLSocketFactory
        val tls = factory.createSocket(connected, host, NativeTransferLimits.HTTPS_PORT, true) as SSLSocket
        onOpen(tls)
        try {
            val params = tls.sslParameters
            params.serverNames = listOf(SNIHostName(host))
            params.endpointIdentificationAlgorithm = "HTTPS"
            tls.sslParameters = params
            tls.soTimeout = NativeTransferLimits.IDLE_TIMEOUT_MS
            tls.startHandshake()
            // Checked again with the platform verifier, whatever the
            // provider did with the endpoint identification above.
            if (!HttpsURLConnection.getDefaultHostnameVerifier().verify(host, tls.session)) {
                throw SSLPeerUnverifiedException("certificate does not match the host")
            }
            Http1.writeRequest(tls.outputStream, head)
            return Http1.readResponse(tls.inputStream, tls)
        } catch (e: IOException) {
            try {
                tls.close()
            } catch (ignored: IOException) {
            }
            throw e
        }
    }
}
