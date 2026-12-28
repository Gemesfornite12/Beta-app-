package com.omnistudio.omnistudioFlutterPrototype

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.omnistudio.omnistudioFlutterPrototype/satellite"
    private var connectivityManager: ConnectivityManager? = null
    private var satelliteCallback: ConnectivityManager.NetworkCallback? = null
    private var boundSatelliteNetwork: Network? = null
    private var pendingBindResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        connectivityManager =
            getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "bindSatelliteNetwork" -> bindSatelliteNetwork(result)
                    "isSatelliteConnected" -> result.success(isSatelliteConnected())
                    "unbindSatelliteNetwork" -> {
                        unbindSatelliteNetwork()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun bindSatelliteNetwork(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 35) {
            result.error(
                "UNSUPPORTED_ANDROID_VERSION",
                "Satellite transport requires Android 15 (API 35) or newer.",
                null
            )
            return
        }
        val manager = connectivityManager ?: run {
            result.error("CONNECTIVITY_UNAVAILABLE", "ConnectivityManager is unavailable.", null)
            return
        }
        if (boundSatelliteNetwork != null) {
            result.success(true)
            return
        }
        if (satelliteCallback != null) {
            pendingBindResult?.error("REQUEST_REPLACED", "A satellite request was replaced.", null)
            pendingBindResult = result
            return
        }

        val builder = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addTransportType(NetworkCapabilities.TRANSPORT_SATELLITE)

        // API 36 adds this capability to requests by default. Removing it allows
        // bandwidth-constrained satellite links to match the request.
        if (Build.VERSION.SDK_INT >= 36) {
            builder.removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_BANDWIDTH_CONSTRAINED)
        }

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                val isSatelliteInternet =
                    capabilities.hasTransport(NetworkCapabilities.TRANSPORT_SATELLITE) &&
                    capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                if (!isSatelliteInternet) return

                if (manager.bindProcessToNetwork(network)) {
                    boundSatelliteNetwork = network
                    pendingBindResult?.success(true)
                    pendingBindResult = null
                } else {
                    pendingBindResult?.error(
                        "SATELLITE_BIND_FAILED",
                        "Android could not bind the app process to the satellite network.",
                        null
                    )
                    pendingBindResult = null
                }
            }

            override fun onLost(network: Network) {
                if (boundSatelliteNetwork == network) {
                    manager.bindProcessToNetwork(null)
                    boundSatelliteNetwork = null
                }
                pendingBindResult?.error(
                    "SATELLITE_NETWORK_LOST",
                    "The satellite network is no longer available.",
                    null
                )
                pendingBindResult = null
                satelliteCallback?.let {
                    try {
                        manager.unregisterNetworkCallback(it)
                    } catch (_: IllegalArgumentException) {
                        // The callback may already have been unregistered.
                    }
                }
                satelliteCallback = null
            }
        }

        pendingBindResult = result
        satelliteCallback = callback
        try {
            // Registering observes an available satellite link; it does not force
            // the modem/provider to establish a new connection.
            manager.registerNetworkCallback(builder.build(), callback)
        } catch (exception: Exception) {
            satelliteCallback = null
            pendingBindResult = null
            result.error("SATELLITE_REQUEST_FAILED", exception.message, null)
        }
    }

    private fun isSatelliteConnected(): Boolean {
        if (Build.VERSION.SDK_INT < 35) return false
        val manager = connectivityManager ?: return false
        val active = manager.activeNetwork ?: return false
        val capabilities = manager.getNetworkCapabilities(active) ?: return false
        return capabilities.hasTransport(NetworkCapabilities.TRANSPORT_SATELLITE)
    }

    private fun unbindSatelliteNetwork() {
        val manager = connectivityManager ?: return
        pendingBindResult?.error("SATELLITE_REQUEST_CANCELLED", "Satellite binding was cancelled.", null)
        pendingBindResult = null
        satelliteCallback?.let {
            try {
                manager.unregisterNetworkCallback(it)
            } catch (_: IllegalArgumentException) {
                // The callback may already have been unregistered.
            }
        }
        satelliteCallback = null
        if (boundSatelliteNetwork != null) {
            manager.bindProcessToNetwork(null)
            boundSatelliteNetwork = null
        }
    }

    override fun onDestroy() {
        unbindSatelliteNetwork()
        super.onDestroy()
    }
}
