package hu.easylinux.widgets;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.media.AudioManager;
import android.widget.RemoteViews;

/** Home-screen mute switch drawn like the iPhone side switch: orange = silent. */
public class MuteWidget extends AppWidgetProvider {

    @Override
    public void onUpdate(Context ctx, AppWidgetManager mgr, int[] ids) {
        refresh(ctx);
    }

    static boolean silent(Context ctx) {
        AudioManager am = (AudioManager) ctx.getSystemService(Context.AUDIO_SERVICE);
        return am.getRingerMode() != AudioManager.RINGER_MODE_NORMAL;
    }

    static void refresh(Context ctx) {
        boolean silent = silent(ctx);
        RemoteViews v = new RemoteViews(ctx.getPackageName(), R.layout.mute_widget);
        v.setImageViewResource(R.id.toggle, silent ? R.drawable.switch_v_silent : R.drawable.switch_v_ring);
        v.setTextViewText(R.id.status, ctx.getString(silent ? R.string.mute_on : R.string.mute_off));
        v.setTextColor(R.id.status, silent ? 0xFFFF9500 : 0xFFFFFFFF);
        Intent i = new Intent(ctx, Toggle.class);
        v.setOnClickPendingIntent(R.id.root, PendingIntent.getBroadcast(ctx, 0, i,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        AppWidgetManager.getInstance(ctx).updateAppWidget(new ComponentName(ctx, MuteWidget.class), v);
    }

    /** Runs on a tap. Silent needs Do Not Disturb access; without it the phone only vibrates. */
    public static class Toggle extends BroadcastReceiver {
        @Override
        public void onReceive(Context ctx, Intent intent) {
            AudioManager am = (AudioManager) ctx.getSystemService(Context.AUDIO_SERVICE);
            if (silent(ctx)) {
                am.setRingerMode(AudioManager.RINGER_MODE_NORMAL);
            } else {
                try {
                    am.setRingerMode(AudioManager.RINGER_MODE_SILENT);
                } catch (SecurityException e) {
                    am.setRingerMode(AudioManager.RINGER_MODE_VIBRATE);
                }
            }
            refresh(ctx);
        }
    }
}
