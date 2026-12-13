package me.ag2s.umdlib;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.fail;

import org.junit.Test;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.zip.DeflaterOutputStream;

import me.ag2s.umdlib.domain.UmdChapters;
import me.ag2s.umdlib.tool.StreamReader;
import me.ag2s.umdlib.tool.UmdUtils;

public class UmdParserRegressionTest {

    @Test
    public void decompress_handlesValidAndTruncatedZlibWithoutHanging() throws Exception {
        byte[] original = "FunRead UMD regression test content".getBytes(StandardCharsets.UTF_8);
        ByteArrayOutputStream compressed = new ByteArrayOutputStream();
        try (DeflaterOutputStream dos = new DeflaterOutputStream(compressed)) {
            dos.write(original);
        }
        byte[] full = compressed.toByteArray();
        assertArrayEquals(original, UmdUtils.decompress(full));

        // Truncated stream must terminate cleanly instead of infinite-looping
        byte[] truncated = new byte[Math.max(2, full.length / 2)];
        System.arraycopy(full, 0, truncated, 0, truncated.length);
        UmdUtils.decompress(truncated);
    }

    @Test
    public void streamReader_handlesShortReadsAndEof() throws IOException {
        byte[] data = new byte[]{0x01, 0x02, 0x03, 0x04};
        InputStream oneByteAtATime = new ByteArrayInputStream(data) {
            @Override
            public synchronized int read(byte[] b, int off, int len) {
                return super.read(b, off, Math.min(1, len));
            }
        };
        StreamReader reader = new StreamReader(oneByteAtATime);
        assertEquals(0x01020304, reader.readInt());
        assertEquals(4L, reader.getOffset());

        try {
            reader.readShort();
            fail("Expected EOFException on truncated stream");
        } catch (EOFException expected) {
            // Expected
        }
    }

    @Test
    public void umdChapters_slicesCachedContentAccurately() throws IOException {
        UmdChapters chapters = new UmdChapters();
        byte[] ch1 = UmdUtils.stringToUnicodeBytes("Chapter 1");
        byte[] ch2 = UmdUtils.stringToUnicodeBytes("Chapter 2");
        chapters.contents.write(ch1);
        chapters.contents.write(ch2);
        chapters.addContentLength(0);
        chapters.addContentLength(ch1.length);
        chapters.setTotalContentLen(ch1.length + ch2.length);

        assertEquals("Chapter 1", chapters.getContentString(0));
        assertEquals("Chapter 2", chapters.getContentString(1));
    }
}
