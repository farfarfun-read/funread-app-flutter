package me.ag2s.umdlib.tool;


import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;

public class StreamReader {
    private final InputStream is;
    private final byte[] scratch = new byte[4];

    public long getOffset() {
        return offset;
    }

    public void setOffset(long offset) {
        this.offset = offset;
    }

    public long getSize() {
        return size;
    }

    public void setSize(long size) {
        this.size = size;
    }

    private long offset;
    private long size;

    private void incCount(int value) {
        if (value > 0) {
            offset += value;
        }
    }

    private void readFully(byte[] b, int off, int len) throws IOException {
        int total = 0;
        while (total < len) {
            int count = is.read(b, off + total, len - total);
            if (count < 0) {
                throw new EOFException("Unexpected end of UMD stream");
            }
            total += count;
        }
        incCount(total);
    }

    public StreamReader(InputStream inputStream) throws IOException {
        this.is = inputStream;
    }

    public short readUint8() throws IOException {
        readFully(scratch, 0, 1);
        return (short) (scratch[0] & 0xFF);
    }

    public byte readByte() throws IOException {
        readFully(scratch, 0, 1);
        return scratch[0];
    }

    public byte[] readBytes(int len) throws IOException {
        if (len < 0) {
            throw new IllegalArgumentException("Length must > 0: " + len);
        }
        if (len == 0) {
            return null;
        }
        byte[] b = new byte[len];
        readFully(b, 0, len);
        return b;
    }

    public String readHex(int len) throws IOException {
        if (len < 1) {
            throw new IllegalArgumentException("Length must > 0: " + len);
        }
        byte[] b = new byte[len];
        readFully(b, 0, len);
        return UmdUtils.toHex(b);
    }

    public short readShort() throws IOException {
        readFully(scratch, 0, 2);
        return (short) (((scratch[0] & 0xFF) << 8) | (scratch[1] & 0xFF));
    }

    public short readShortLe() throws IOException {
        readFully(scratch, 0, 2);
        return (short) (((scratch[1] & 0xFF) << 8) | (scratch[0] & 0xFF));
    }

    public int readInt() throws IOException {
        readFully(scratch, 0, 4);
        return ((scratch[0] & 0xFF) << 24) | ((scratch[1] & 0xFF) << 16) |
                ((scratch[2] & 0xFF) << 8) | (scratch[3] & 0xFF);
    }

    public int readIntLe() throws IOException {
        readFully(scratch, 0, 4);
        return ((scratch[3] & 0xFF) << 24) | ((scratch[2] & 0xFF) << 16) |
                ((scratch[1] & 0xFF) << 8) | (scratch[0] & 0xFF);
    }

    public void skip(int len) throws IOException {
        readBytes(len);
    }

    public byte[] read(byte[] b) throws IOException {
        readFully(b, 0, b.length);
        return b;
    }

    public byte[] read(byte[] b, int off, int len) throws IOException {
        readFully(b, off, len);
        return b;
    }
}
