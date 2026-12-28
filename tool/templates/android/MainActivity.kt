package com.omnistudio.omnistudioFlutterPrototype

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.omnistudio.omnistudioFlutterPrototype/satellite"
    private val eventChannelName = "com.omnistudio.omnistudioFlutterPrototype/satellite/events"
    private val MAX_CONSTRAINED_DOWNSTREAM_KBPS = 1_000
    private val MAX_CONSTRAINED_UPSTREAM_KBPS = 256
    private val mainThreadHandler = Handler(Looper.getMainLooper())
    private var connectivityManager: ConnectivityManager? = null
    private var satelliteCallback: ConnectivityManager.NetworkCallback? = null
    private var satelliteHandlerThread: HandlerThread? = null
    private var satelliteHandler: Handler? = null
    // Accessed only on Android's main thread; network callbacks are marshalled below.
    private val satelliteNetworks = mutableSetOf<Network>()
    private var eventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        connectivityManager =
            getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    eventSink?.success(isSatelliteConnected())
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startSatelliteMonitoring", "bindSatelliteNetwork" ->
                        result.success(startSatelliteMonitoring())
                    "isSatelliteConnected" -> result.success(isSatelliteConnected())
                    "stopSatelliteMonitoring", "unbindSatelliteNetwork" -> {
                        stopSatelliteMonitoring()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // Android's manifest opt-in and best-matching callback allow constrained
        // satellite networks to be observed without binding the whole process.
        startSatelliteMonitoring()
    }

    private fun startSatelliteMonitoring(): Boolean {
        if (Build.VERSION.SDK_INT < 35) return false
        val manager = connectivityManager ?: return false
        if (satelliteCallback != null) return true

        val handlerThread = HandlerThread("SatelliteNetworkMonitor")
        handlerThread.start()
        val handler = Handler(handlerThread.looper)
        satelliteHandlerThread = handlerThread
        satelliteHandler = handler

        val builder = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)

        // Android 16 adds this capability to requests by default. Removing it
        // explicitly opts this callback into bandwidth-constrained networks.
        if (Build.VERSION.SDK_INT >= 36) {
            builder.removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_BANDWIDTH_CONSTRAINED)
        }

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                // ConnectivityManager invokes this callback on SatelliteNetworkMonitor.
                // Flutter EventSink and the state set are confined to Android's main thread.
                mainThreadHandler.post {
                    if (satelliteCallback != null) {
                        if (isSatelliteOrConstrained(capabilities)) {
                            satelliteNetworks.add(network)
                        } else {
                            satelliteNetworks.remove(network)
                        }
                        publishSatelliteState()
                    }
                }
            }

            override fun onLost(network: Network) {
                mainThreadHandler.post {
                    if (satelliteCallback != null) {
                        satelliteNetworks.remove(network)
                        publishSatelliteState()
                    }
                }
            }
        }

        satelliteCallback = callback
        return try {
            // Match Android's constrained-network guidance: use the best matching
            // Internet network and dispatch callbacks on a dedicated handler thread.
            manager.registerBestMatchingNetworkCallback(builder.build(), callback, handler)
            true
        } catch (_: Exception) {
            satelliteCallback = null
            satelliteHandler = null
            satelliteHandlerThread = null
            handlerThread.quitSafely()
            false
        }
    }

    private fun isSatelliteOrConstrained(capabilities: NetworkCapabilities): Boolean {
        if (!capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) return false
        val isSatellite = capabilities.hasTransport(NetworkCapabilities.TRANSPORT_SATELLITE)
        val isBandwidthConstrained = Build.VERSION.SDK_INT >= 36 &&
            !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_BANDWIDTH_CONSTRAINED)
        // Carrier Direct-to-Cell may be exposed as cellular rather than satellite.
        // Keep the link-rate heuristic as a fallback, not as the primary signal.
        val downstreamKbps = capabilities.linkDownstreamBandwidthKbps
        val upstreamKbps = capabilities.linkUpstreamBandwidthKbps
        val isLowBandwidth =
            (downstreamKbps in 1..MAX_CONSTRAINED_DOWNSTREAM_KBPS) ||
            (upstreamKbps in 1..MAX_CONSTRAINED_UPSTREAM_KBPS)
        return isSatellite || isBandwidthConstrained || isLowBandwidth
    }

    private fun isSatelliteConnected(): Boolean = satelliteNetworks.isNotEmpty()

    // All callers of this method run on the Android main thread.
    private fun publishSatelliteState() {
        eventSink?.success(isSatelliteConnected())
    }

    private fun stopSatelliteMonitoring() {
        val manager = connectivityManager
        satelliteCallback?.let {
            try {
                manager?.unregisterNetworkCallback(it)
            } catch (_: IllegalArgumentException) {
                // The callback may already have been unregistered.
            }
        }
        satelliteCallback = null
        satelliteNetworks.clear()
        publishSatelliteState()
        satelliteHandler = null
        satelliteHandlerThread?.quitSafely()
        satelliteHandlerThread = null
    }

    override fun onDestroy() {
        stopSatelliteMonitoring()
        super.onDestroy()
    }
}
