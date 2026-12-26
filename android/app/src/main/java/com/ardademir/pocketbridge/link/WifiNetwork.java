package com.ardademir.pocketbridge.link;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.RouteInfo;

import java.net.InetAddress;
import java.net.Socket;

/**
 * The Wi-Fi network that the phone shares with the Mac. If it has no internet, Android keeps mobile data as the
 * default network, and a connection that does not name the Wi-Fi network never gets to the Mac.
 */
public final class WifiNetwork {
    private WifiNetwork() {}

    /** @return the phone's Wi-Fi network, with or without internet; null if off Wi-Fi */
    @SuppressWarnings("deprecation")
    public static Network current(Context context) {
        try {
            ConnectivityManager manager = connectivityManager(context);
            if (manager == null) return null;
            for (Network network : manager.getAllNetworks()) {
                NetworkCapabilities capabilities = manager.getNetworkCapabilities(network);
                if (capabilities != null && capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                    // A VPN also counts as Wi-Fi while it runs over one.
                    && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) {
                    return network;
                }
            }
        } catch (Exception ignored) {
        }
        return null;
    }

    /**
     * A new socket for a connection to the Mac. It uses the Wi-Fi network if the Mac is in it. Otherwise, for example
     * when the Mac is in the phone's own hotspot, Android finds the way. Not on the main thread.
     */
    public static Socket newSocket(Context context, String macAddress) {
        Socket socket = new Socket();
        try {
            Network wifi = current(context);
            if (wifi != null && contains(connectivityManager(context).getLinkProperties(wifi), macAddress)) {
                wifi.bindSocket(socket);
            }
        } catch (Exception ignored) {
            // A VPN can forbid it. The socket then goes the way of all others, which may lead to the Mac as well.
        }
        return socket;
    }

    /** Whether the address is one of the network itself, not one behind its router. */
    private static boolean contains(LinkProperties network, String address) throws Exception {
        InetAddress wanted = InetAddress.getByName(address);
        for (RouteInfo route : network.getRoutes()) {
            if (!route.isDefaultRoute() && route.matches(wanted)) return true;
        }
        return false;
    }

    private static ConnectivityManager connectivityManager(Context context) {
        return (ConnectivityManager) context.getSystemService(Context.CONNECTIVITY_SERVICE);
    }
}
