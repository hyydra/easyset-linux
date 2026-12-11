package hu.easylinux.widgets;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.widget.RemoteViews;

/**
 * Home-screen switch for Wireless debugging (adb over Wi-Fi), drawn like the mute switch: green = on. It writes the system setting
 * Settings.Global.ADB_WIFI_ENABLED, which needs WRITE_SECURE_SETTINGS; build.sh grants that over adb.
 */
public class WifiDebugWidget extends AppWidgetProvider {
    // Settings.Global.ADB_WIFI_ENABLED only exists from API 30; the widgets are built against API 23.
    static final String SETTING = "adb_wifi_enabled";

    @Override
    public void onUpdate(Context ctx, AppWidgetManager mgr, int[] ids) {
        refresh(ctx, false);
    }

    static boolean enabled(Context ctx) {
        return Settings.Global.getInt(ctx.getContentResolver(), SETTING, 0) == 1;
    }

    static void refresh(Context ctx, boolean denied) {
        boolean on = enabled(ctx);
        RemoteViews v = new RemoteViews(ctx.getPackageName(), R.layout.wifidebug_widget);
        v.setImageViewResource(R.id.toggle, on ? R.drawable.switch_v_on : R.drawable.switch_v_ring);
        v.setTextViewText(R.id.status, ctx.getString(denied ? R.string.wifidebug_denied
                : on ? R.string.wifidebug_on : R.string.wifidebug_off));
        v.setTextColor(R.id.status, denied ? 0xFFFF3B30 : on ? 0xFF34C759 : 0xFFFFFFFF);
        Intent i = new Intent(ctx, Toggle.class);
        v.setOnClickPendingIntent(R.id.root, PendingIntent.getBroadcast(ctx, 0, i,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        AppWidgetManager.getInstance(ctx).updateAppWidget(new ComponentName(ctx, WifiDebugWidget.class), v);
    }

    /** Runs on a tap: flips the setting, then re-reads the real state a moment later. */
    public static class Toggle extends BroadcastReceiver {
        @Override
        public void onReceive(final Context ctx, Intent intent) {
            boolean denied = false;
            try {
                Settings.Global.putInt(ctx.getContentResolver(), SETTING, enabled(ctx) ? 0 : 1);
            } catch (SecurityException e) {
                denied = true;
            }
            refresh(ctx, denied);
            final PendingResult done = goAsync();
            new Handler(Looper.getMainLooper()).postDelayed(new Runnable() {
                @Override
                public void run() {
                    refresh(ctx, false);
                    done.finish();
                }
            }, 1500);
        }
    }
}
