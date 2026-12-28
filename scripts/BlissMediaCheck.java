import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Movie;
import android.graphics.ImageFormat;
import android.media.Image;
import android.media.ImageReader;
import android.media.MediaCodec;
import android.media.MediaCodecList;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.util.Log;
import java.nio.ByteBuffer;

/** Decodes synthetic fixtures inside the guest; no network or playback app needed. */
public final class BlissMediaCheck {
    private static final String DIR = "/system/etc/bliss-media-check/";

    private static String decode(String mime) throws Exception {
        MediaExtractor extractor = new MediaExtractor();
        MediaCodec codec = null;
        ImageReader surface = null;
        try {
            extractor.setDataSource(DIR + "sample.mp4");
            MediaFormat format = null;
            for (int i = 0; i < extractor.getTrackCount(); i++) {
                MediaFormat track = extractor.getTrackFormat(i);
                if (mime.equals(track.getString(MediaFormat.KEY_MIME))) {
                    format = track;
                    extractor.selectTrack(i);
                    break;
                }
            }
            if (format == null) throw new IllegalStateException("Missing " + mime);
            // Check the decoder Android would choose for this stream, including its rank.
            String selected = new MediaCodecList(MediaCodecList.REGULAR_CODECS).findDecoderForFormat(format);
            if (selected == null || !(selected.startsWith("OMX.ffmpeg.") || selected.startsWith("OMX.google."))) {
                throw new IllegalStateException("Expected a software OMX decoder for " + mime + ", got " + selected);
            }
            codec = MediaCodec.createByCodecName(selected);
            if (mime.startsWith("video/")) {
                surface = ImageReader.newInstance(format.getInteger(MediaFormat.KEY_WIDTH),
                        format.getInteger(MediaFormat.KEY_HEIGHT), ImageFormat.YUV_420_888, 4);
            }
            codec.configure(format, surface == null ? null : surface.getSurface(), null, 0);
            codec.start();
            String name = codec.getName();
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            boolean inputDone = false;
            int outputs = 0;
            long deadline = android.os.SystemClock.elapsedRealtime() + 30_000;
            while (android.os.SystemClock.elapsedRealtime() < deadline) {
                if (!inputDone) {
                    int index = codec.dequeueInputBuffer(10_000);
                    if (index >= 0) {
                        ByteBuffer input = codec.getInputBuffer(index);
                        int size = extractor.readSampleData(input, 0);
                        inputDone = size < 0;
                        codec.queueInputBuffer(index, 0, Math.max(size, 0),
                                inputDone ? 0 : extractor.getSampleTime(),
                                inputDone ? MediaCodec.BUFFER_FLAG_END_OF_STREAM : 0);
                        if (!inputDone) extractor.advance();
                    }
                }
                int index = codec.dequeueOutputBuffer(info, 10_000);
                if (index >= 0) {
                    boolean eos = (info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0;
                    if (surface == null && info.size > 0) outputs++;
                    codec.releaseOutputBuffer(index, surface != null && !eos);
                    if (surface != null) {
                        // The surface owns the video data; a MediaCodec output buffer
                        // can have size zero even when it produces a real frame.
                        outputs += readFrames(surface, eos ? 1000 : 30);
                    }
                    if (eos) {
                        if (outputs < 2) throw new IllegalStateException(name + " produced only " + outputs + " samples");
                        return name;
                    }
                }
            }
            throw new IllegalStateException("Decoder timeout for " + mime);
        } finally {
            if (codec != null) codec.release();
            if (surface != null) surface.close();
            extractor.release();
        }
    }

    private static int readFrames(ImageReader surface, long waitMs) throws InterruptedException {
        int frames = 0;
        long deadline = android.os.SystemClock.elapsedRealtime() + waitMs;
        do {
            try (Image frame = surface.acquireNextImage()) {
                if (frame != null && frame.getPlanes()[0].getBuffer().hasRemaining()) frames++;
            }
            Thread.sleep(5);
        } while (android.os.SystemClock.elapsedRealtime() < deadline);
        return frames;
    }

    @SuppressWarnings("deprecation")
    private static void checkGif() {
        Movie gif = Movie.decodeFile(DIR + "sample.gif");
        if (gif == null || gif.duration() <= 0) throw new IllegalStateException("Cannot decode GIF");
        Bitmap bitmap = Bitmap.createBitmap(gif.width(), gif.height(), Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(bitmap);
        gif.setTime(0);
        gif.draw(canvas, 0, 0);
        int first = bitmap.getPixel(0, 0);
        gif.setTime(gif.duration() * 3 / 4);
        gif.draw(canvas, 0, 0);
        if (bitmap.getPixel(0, 0) == first) throw new IllegalStateException("GIF frame did not change");
        bitmap.recycle();
    }

    public static void main(String[] args) throws Exception {
        checkGif();
        Log.i("BlissMedia", "GIF frame change OK");
        String audio = decode("audio/mp4a-latm");
        Log.i("BlissMedia", "AAC decode OK: " + audio);
        String video = decode("video/avc");
        Log.i("BlissMedia", "PASS video=" + video + " audio=" + audio + " gif=animated");
    }
}
