package org.funread.testvoice;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.os.Bundle;

/** Supply the emulator fixture URL without composing it through the Chinese IME. */
public final class ReplayClipboard extends Activity {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        int port = getIntent().getIntExtra("port", 0);
        String path = getIntent().getStringExtra("path");
        if (port > 0 && port <= 65535 && ("/rules".equals(path) || "/527".equals(path))) {
            String url = "http://10.0.2.2:" + port + path;
            getSystemService(ClipboardManager.class).setPrimaryClip(ClipData.newPlainText("fixture", url));
        }
        finish();
    }
}
