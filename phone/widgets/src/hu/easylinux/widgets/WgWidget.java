package hu.easylinux.widgets;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.Handler;
import android.os.Looper;
import android.widget.RemoteViews;

/** Home-screen switch for a WireGuard tunnel, driven through the WireGuard app's own intent API. */
public class WgWidget extends AppWidgetProvider {
    static final String WG_PACKAGE = "com.wireguard.android";
    static final String ACTION_UP = "com.wireguard.android.action.SET_TUNNEL_UP";
    static final String ACTION_DOWN = "com.wireguard.android.action.SET_TUNNEL_DOWN";

    @Override
    public void onUpdate(Context ctx, AppWidgetManager mgr, int[] ids) {
        refresh(ctx, false, false);
    }

    /** True while any VPN network is up (this is the WireGuard tunnel unless another VPN runs). */
    static boolean vpnUp(Context ctx) {
        ConnectivityManager cm = (ConnectivityManager) ctx.getSystemService(Context.CONNECTIVITY_SERVICE);
        for (Network n : cm.getAllNetworks()) {
            NetworkCapabilities c = cm.getNetworkCapabilities(n);
            if (c != null && c.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) {
                return true;
            }
        }
        return false;
    }

    static void refresh(Context ctx, boolean busy, boolean wantUp) {
        boolean up = busy ? wantUp : vpnUp(ctx);
        RemoteViews v = new RemoteViews(ctx.getPackageName(), R.layout.wg_widget);
        v.setImageViewResource(R.id.toggle, up ? R.drawable.switch_h_on : R.drawable.switch_h_off);
        v.setTextViewText(R.id.status, busy ? ctx.getString(R.string.wg_working)
                : ctx.getString(up ? R.string.wg_on : R.string.wg_off));
        Intent i = new Intent(ctx, Toggle.class);
        v.setOnClickPendingIntent(R.id.root, PendingIntent.getBroadcast(ctx, 0, i,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        AppWidgetManager.getInstance(ctx).updateAppWidget(new ComponentName(ctx, WgWidget.class), v);
    }

    /** Runs on a tap: asks the WireGuard app to flip the tunnel, then re-reads the real state. */
    public static class Toggle extends BroadcastReceiver {
        @Override
        public void onReceive(final Context ctx, Intent intent) {
            boolean wantUp = !vpnUp(ctx);
            Intent wg = new Intent(wantUp ? ACTION_UP : ACTION_DOWN);
            wg.setPackage(WG_PACKAGE);
            wg.putExtra("tunnel", ctx.getString(R.string.tunnel));
            ctx.sendBroadcast(wg);
            refresh(ctx, true, wantUp);
            final PendingResult done = goAsync();
            new Handler(Looper.getMainLooper()).postDelayed(new Runnable() {
                @Override
                public void run() {
                    refresh(ctx, false, false);
                    done.finish();
                }
            }, 2500);
        }
    }
}
