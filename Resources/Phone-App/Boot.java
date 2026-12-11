package home.asgard.shell;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Starts the messages listener (Notify) after the phone restarts and after the
 * app is updated, so notifications keep coming without opening the app first.
 * Notify.sync decides: only if this app has a `who`, the bell in the chat is
 * on and Android allows its notifications.
 */
public final class Boot extends BroadcastReceiver {
    @Override public void onReceive(Context c, Intent i) {
        String a = i == null ? null : i.getAction();
        if (Intent.ACTION_BOOT_COMPLETED.equals(a) || Intent.ACTION_MY_PACKAGE_REPLACED.equals(a)) Notify.sync(c);
    }
}
