package com.omnistudio.omnistudioFlutterPrototype

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.omnistudio.omnistudioFlutterPrototype/satellite"
    private val eventChannelName = "com.omnistudio.omnistudioFlutterPrototype/satellite/events"
    private val MAX_CONSTRAINED_DOWNSTREAM_KBPS = 1_000
    private val MAX_CONSTRAINED_UPSTREAM_KBPS = 256
    private var connectivityManager: ConnectivityManager? = null
    private var satelliteCallback: ConnectivityManager.NetworkCallback? = null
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

        // Start automatically as soon as the Flutter engine is ready. The manifest
        // opt-in lets Android offer a constrained satellite network when appropriate;
        // this callback only observes it and never forces process-wide network binding.
        startSatelliteMonitoring()
    }

    private fun startSatelliteMonitoring(): Boolean {
        if (Build.VERSION.SDK_INT < 35) return false
        val manager = connectivityManager ?: return false
        if (satelliteCallback != null) return true

        val builder = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)

        // API 36 adds this capability to requests by default. Removing it allows
        // constrained links to match; native satellite transport is also detected.
        if (Build.VERSION.SDK_INT >= 36) {
            builder.removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_BANDWIDTH_CONSTRAINED)
        }

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                if (isSatelliteOrConstrained(capabilities)) {
                    satelliteNetworks.add(network)
                } else {
                    satelliteNetworks.remove(network)
                }
                publishSatelliteState()
            }

            override fun onLost(network: Network) {
                satelliteNetworks.remove(network)
                publishSatelliteState()
            }
        }

        satelliteCallback = callback
        return try {
            // Observes matching networks; it does not turn on a modem or select a provider.
            manager.registerNetworkCallback(builder.build(), callback)
            true
        } catch (_: Exception) {
            satelliteCallback = null
            false
        }
    }

    private fun isSatelliteOrConstrained(capabilities: NetworkCapabilities): Boolean {
        if (!capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) return false
        val isSatellite = capabilities.hasTransport(NetworkCapabilities.TRANSPORT_SATELLITE)
        val isBandwidthConstrained = Build.VERSION.SDK_INT >= 36 &&
            !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_BANDWIDTH_CONSTRAINED)
        // Some carrier Direct-to-Cell links are exposed as cellular rather than
        // TRANSPORT_SATELLITE. Use Android's estimated link rates as a fallback
        // so media switches to data-saver mode without asking the user to toggle it.
        val downstreamKbps = capabilities.linkDownstreamBandwidthKbps
        val upstreamKbps = capabilities.linkUpstreamBandwidthKbps
        val isLowBandwidth =
            (downstreamKbps in 1..MAX_CONSTRAINED_DOWNSTREAM_KBPS) ||
            (upstreamKbps in 1..MAX_CONSTRAINED_UPSTREAM_KBPS)
        return isSatellite || isBandwidthConstrained || isLowBandwidth
    }

    private fun isSatelliteConnected(): Boolean = satelliteNetworks.isNotEmpty()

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
    }

    override fun onDestroy() {
        stopSatelliteMonitoring()
        super.onDestroy()
    }
}
