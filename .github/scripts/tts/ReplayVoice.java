package org.funread.testvoice;

import android.media.AudioFormat;
import android.speech.tts.SynthesisCallback;
import android.speech.tts.SynthesisRequest;
import android.speech.tts.TextToSpeech;
import android.speech.tts.TextToSpeechService;
import android.util.Log;

/** Offline Android TTS engine for the disposable emulator. Never logs the requested text. */
public final class ReplayVoice extends TextToSpeechService {
    private static final String TAG = "FunReadTestVoice";
    private static final int SAMPLE_RATE = 8000;
    private volatile boolean stopped;

    @Override
    protected String[] onGetLanguage() {
        return new String[]{"zho", "CHN", ""};
    }

    @Override
    protected int onIsLanguageAvailable(String language, String country, String variant) {
        return TextToSpeech.LANG_COUNTRY_AVAILABLE;
    }

    @Override
    protected int onLoadLanguage(String language, String country, String variant) {
        return onIsLanguageAvailable(language, country, variant);
    }

    @Override
    protected void onStop() {
        stopped = true;
    }

    @Override
    protected void onSynthesizeText(SynthesisRequest request, SynthesisCallback callback) {
        stopped = false;
        String text = request.getCharSequenceText().toString();
        if (text.contains("合成失败样例")) {
            Log.i(TAG, "synthesis-error");
            callback.error(TextToSpeech.ERROR_SYNTHESIS);
            callback.done();
            return;
        }
        if (callback.start(SAMPLE_RATE, AudioFormat.ENCODING_PCM_16BIT, 1) != TextToSpeech.SUCCESS) {
            return;
        }
        boolean paragraph = text.contains("窗外细雨");
        boolean resumed = text.contains("接续朗读样例");
        if (paragraph) {
            Log.i(TAG, "paragraph");
            int start = text.length() / 2;
            callback.rangeStart(SAMPLE_RATE, start, start + 1);
        } else if (resumed) {
            Log.i(TAG, "next-paragraph");
        }
        // Keep the paragraph open for the real media session to pause or skip.
        // Titles and other short requests finish in a fraction of a second.
        byte[] pcm = new byte[Math.min(callback.getMaxBufferSize(), 1600)];
        int bytes = paragraph || resumed ? SAMPLE_RATE * 2 * 90 : 1600;
        while (bytes > 0 && !stopped) {
            int size = Math.min(pcm.length, bytes);
            if (callback.audioAvailable(pcm, 0, size) != TextToSpeech.SUCCESS) {
                return;
            }
            bytes -= size;
        }
        if (!stopped) {
            callback.done();
        }
    }
}
