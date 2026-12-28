import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Movie;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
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
            // Exercise Android's own fallback rather than decoding on the CI host.
            for (MediaCodecInfo info : new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
                if (!info.isEncoder() && info.isSoftwareOnly() &&
                        java.util.Arrays.asList(info.getSupportedTypes()).contains(mime) &&
                        info.getName().startsWith("c2.android.")) {
                    codec = MediaCodec.createByCodecName(info.getName());
                    break;
                }
            }
            if (codec == null) throw new IllegalStateException("No AOSP CPU decoder for " + mime);
            codec.configure(format, null, null, 0);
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
                    if (info.size > 0) outputs++;
                    codec.releaseOutputBuffer(index, false);
                    if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        if (outputs < 2) throw new IllegalStateException("Too little decoded output for " + mime);
                        return name;
                    }
                }
            }
            throw new IllegalStateException("Decoder timeout for " + mime);
        } finally {
            if (codec != null) codec.release();
            extractor.release();
        }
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
        String video = decode("video/avc");
        String audio = decode("audio/mp4a-latm");
        checkGif();
        Log.i("BlissMedia", "PASS video=" + video + " audio=" + audio + " gif=animated");
    }
}
