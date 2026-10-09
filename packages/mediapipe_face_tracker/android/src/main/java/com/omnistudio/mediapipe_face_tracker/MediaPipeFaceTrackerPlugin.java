package com.omnistudio.mediapipe_face_tracker;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Matrix;
import android.graphics.SurfaceTexture;
import android.graphics.Rect;
import android.graphics.YuvImage;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.Surface;

import androidx.annotation.NonNull;
import androidx.camera.core.CameraSelector;
import androidx.camera.core.ImageAnalysis;
import androidx.camera.core.ImageCapture;
import androidx.camera.core.ImageCaptureException;
import androidx.camera.core.ImageProxy;
import androidx.camera.core.Preview;
import androidx.camera.lifecycle.ProcessCameraProvider;
import androidx.core.app.ActivityCompat;
import io.flutter.plugin.common.PluginRegistry;
import androidx.core.content.ContextCompat;
import androidx.lifecycle.Lifecycle;
import androidx.lifecycle.LifecycleOwner;
import androidx.lifecycle.LifecycleRegistry;

import com.google.common.util.concurrent.ListenableFuture;
import com.google.mediapipe.framework.image.BitmapImageBuilder;
import com.google.mediapipe.framework.image.MPImage;
import com.google.mediapipe.tasks.core.BaseOptions;
import com.google.mediapipe.tasks.vision.core.RunningMode;
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarker;
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarkerResult;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.view.TextureRegistry;

/** Camera frames are processed in native memory; only face landmarks are emitted to Dart. */
public final class MediaPipeFaceTrackerPlugin implements FlutterPlugin, ActivityAware,
        MethodChannel.MethodCallHandler, EventChannel.StreamHandler,
        PluginRegistry.RequestPermissionsResultListener {
    private static final int CAMERA_PERMISSION_REQUEST = 57124;
    private static final String MODEL = "face_landmarker.task";

    private Context appContext;
    private Activity activity;
    private FlutterPluginBinding pluginBinding;
    private MethodChannel methodChannel;
    private EventChannel eventChannel;
    private EventChannel.EventSink eventSink;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private TextureRegistry.SurfaceTextureEntry textureEntry;
    private Surface previewSurface;
    private ProcessCameraProvider cameraProvider;
    private Preview preview;
    private ImageCapture imageCapture;
    private ImageAnalysis imageAnalysis;
    private ExecutorService analysisExecutor;
    private FaceLandmarker landmarker;
    private CameraLifecycleOwner cameraLifecycleOwner;
    private MethodChannel.Result pendingStart;
    private boolean running = false;
    private long lastTimestampMs = 0;

    @Override public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        pluginBinding = binding;
        appContext = binding.getApplicationContext();
        methodChannel = new MethodChannel(binding.getBinaryMessenger(), "omnistudio/face_tracker");
        eventChannel = new EventChannel(binding.getBinaryMessenger(), "omnistudio/face_tracker/events");
        methodChannel.setMethodCallHandler(this);
        eventChannel.setStreamHandler(this);
    }

    @Override public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "start":
                start(result);
                break;
            case "stop":
                stopCamera();
                result.success(null);
                break;
            case "capture":
                capture(result);
                break;
            case "dispose":
                stopCamera();
                result.success(null);
                break;
            default:
                result.notImplemented();
        }
    }

    private void start(MethodChannel.Result result) {
        if (running && textureEntry != null) {
            Map<String, Object> response = new HashMap<>();
            response.put("textureId", textureEntry.id());
            result.success(response);
            return;
        }
        if (activity == null) {
            result.error("no_activity", "Camera needs a foreground Android activity", null);
            return;
        }
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA)
                != PackageManager.PERMISSION_GRANTED) {
            pendingStart = result;
            ActivityCompat.requestPermissions(activity, new String[]{Manifest.permission.CAMERA},
                    CAMERA_PERMISSION_REQUEST);
            return;
        }
        openCamera(result);
    }

    @Override public boolean onRequestPermissionsResult(int requestCode, @NonNull String[] permissions,
                                                         @NonNull int[] grantResults) {
        if (requestCode != CAMERA_PERMISSION_REQUEST) return false;
        MethodChannel.Result result = pendingStart;
        pendingStart = null;
        if (result == null) return true;
        if (grantResults.length > 0 && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            openCamera(result);
        } else {
            result.error("camera_permission_denied", "Camera permission was denied", null);
        }
        return true;
    }

    private void openCamera(MethodChannel.Result result) {
        try {
            BaseOptions baseOptions = BaseOptions.builder().setModelAssetPath(MODEL).build();
            FaceLandmarker.FaceLandmarkerOptions options = FaceLandmarker.FaceLandmarkerOptions.builder()
                    .setBaseOptions(baseOptions)
                    .setRunningMode(RunningMode.VIDEO)
                    .setNumFaces(1)
                    .setMinFaceDetectionConfidence(0.5f)
                    .setMinFacePresenceConfidence(0.5f)
                    .setMinTrackingConfidence(0.5f)
                    .build();
            landmarker = FaceLandmarker.createFromOptions(appContext, options);
            analysisExecutor = Executors.newSingleThreadExecutor();
            textureEntry = pluginBinding.getTextureRegistry().createSurfaceTexture();
            SurfaceTexture surfaceTexture = textureEntry.surfaceTexture();
            surfaceTexture.setDefaultBufferSize(720, 1280);
            previewSurface = new Surface(surfaceTexture);
            cameraLifecycleOwner = new CameraLifecycleOwner();
            cameraLifecycleOwner.registry.handleLifecycleEvent(Lifecycle.Event.ON_CREATE);
            cameraLifecycleOwner.registry.handleLifecycleEvent(Lifecycle.Event.ON_START);
            cameraLifecycleOwner.registry.handleLifecycleEvent(Lifecycle.Event.ON_RESUME);
            int rotation = activity.getWindowManager().getDefaultDisplay().getRotation();
            preview = new Preview.Builder().setTargetRotation(rotation).build();
            preview.setSurfaceProvider(ContextCompat.getMainExecutor(appContext), request ->
                    request.provideSurface(previewSurface, ContextCompat.getMainExecutor(appContext), ignored -> {}));
            imageCapture = new ImageCapture.Builder().setTargetRotation(rotation)
                    .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY).build();
            imageAnalysis = new ImageAnalysis.Builder().setTargetRotation(rotation)
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_YUV_420_888)
                    .build();
            imageAnalysis.setAnalyzer(analysisExecutor, this::analyze);
            ListenableFuture<ProcessCameraProvider> providerFuture = ProcessCameraProvider.getInstance(appContext);
            providerFuture.addListener(() -> {
                try {
                    cameraProvider = providerFuture.get();
                    cameraProvider.bindToLifecycle(cameraLifecycleOwner,
                            CameraSelector.DEFAULT_FRONT_CAMERA, preview, imageCapture, imageAnalysis);
                    running = true;
                    Map<String, Object> response = new HashMap<>();
                    response.put("textureId", textureEntry.id());
                    result.success(response);
                } catch (Exception error) {
                    releaseCamera();
                    result.error("camera_start_failed", error.getMessage(), null);
                }
            }, ContextCompat.getMainExecutor(appContext));
        } catch (Exception error) {
            releaseCamera();
            result.error("mediapipe_start_failed", error.getMessage(), null);
        }
    }

    private void analyze(@NonNull ImageProxy proxy) {
        Bitmap bitmap = null;
        MPImage mpImage = null;
        try {
            if (landmarker == null) return;
            bitmap = toUprightBitmap(proxy);
            if (bitmap == null) return;
            long timestamp = SystemClock.uptimeMillis();
            if (timestamp <= lastTimestampMs) timestamp = lastTimestampMs + 1;
            lastTimestampMs = timestamp;
            mpImage = new BitmapImageBuilder(bitmap).build();
            FaceLandmarkerResult result;
            synchronized (this) {
                if (landmarker == null) return;
                result = landmarker.detectForVideo(mpImage, timestamp);
            }
            List<List<List<Float>>> faces = new ArrayList<>();
            for (List<com.google.mediapipe.tasks.components.containers.NormalizedLandmark> face
                    : result.faceLandmarks()) {
                List<List<Float>> points = new ArrayList<>(face.size());
                for (com.google.mediapipe.tasks.components.containers.NormalizedLandmark point : face) {
                    points.add(Arrays.asList(point.x(), point.y(), point.z()));
                }
                faces.add(points);
            }
            Map<String, Object> payload = new HashMap<>();
            payload.put("width", bitmap.getWidth());
            payload.put("height", bitmap.getHeight());
            payload.put("mirrored", true);
            payload.put("faces", faces);
            mainHandler.post(() -> { if (eventSink != null) eventSink.success(payload); });
        } catch (Exception ignored) {
            // A malformed/transient frame should not kill the analyzer loop.
        } finally {
            if (mpImage != null) mpImage.close();
            if (bitmap != null && !bitmap.isRecycled()) bitmap.recycle();
            proxy.close();
        }
    }

    private Bitmap toUprightBitmap(ImageProxy image) throws Exception {
        int width = image.getWidth();
        int height = image.getHeight();
        ImageProxy.PlaneProxy[] planes = image.getPlanes();
        ByteBuffer yBuffer = planes[0].getBuffer();
        ByteBuffer uBuffer = planes[1].getBuffer();
        ByteBuffer vBuffer = planes[2].getBuffer();
        byte[] nv21 = new byte[width * height * 3 / 2];
        int output = 0;
        for (int row = 0; row < height; row++) {
            int rowStart = row * planes[0].getRowStride();
            for (int col = 0; col < width; col++) nv21[output++] = yBuffer.get(rowStart + col);
        }
        int chromaHeight = height / 2;
        int chromaWidth = width / 2;
        for (int row = 0; row < chromaHeight; row++) {
            for (int col = 0; col < chromaWidth; col++) {
                int uvIndex = row * planes[1].getRowStride() + col * planes[1].getPixelStride();
                int vuIndex = row * planes[2].getRowStride() + col * planes[2].getPixelStride();
                nv21[output++] = vBuffer.get(vuIndex);
                nv21[output++] = uBuffer.get(uvIndex);
            }
        }
        ByteArrayOutputStream jpeg = new ByteArrayOutputStream();
        new YuvImage(nv21, android.graphics.ImageFormat.NV21, width, height, null)
                .compressToJpeg(new Rect(0, 0, width, height), 82, jpeg);
        byte[] bytes = jpeg.toByteArray();
        Bitmap raw = BitmapFactory.decodeByteArray(bytes, 0, bytes.length);
        int rotation = image.getImageInfo().getRotationDegrees();
        if (rotation == 0) return raw;
        Matrix matrix = new Matrix();
        matrix.postRotate(rotation);
        Bitmap rotated = Bitmap.createBitmap(raw, 0, 0, raw.getWidth(), raw.getHeight(), matrix, true);
        if (rotated != raw) raw.recycle();
        return rotated;
    }

    private void capture(MethodChannel.Result result) {
        if (!running || imageCapture == null) {
            result.error("camera_not_running", "Camera is not running", null);
            return;
        }
        File output = new File(appContext.getCacheDir(), "omnistudio_capture_" + SystemClock.uptimeMillis() + ".jpg");
        ImageCapture.OutputFileOptions options = new ImageCapture.OutputFileOptions.Builder(output).build();
        imageCapture.takePicture(options, ContextCompat.getMainExecutor(appContext),
                new ImageCapture.OnImageSavedCallback() {
                    @Override public void onImageSaved(@NonNull ImageCapture.OutputFileResults outputFileResults) {
                        result.success(output.getAbsolutePath());
                    }
                    @Override public void onError(@NonNull ImageCaptureException exception) {
                        result.error("capture_failed", exception.getMessage(), null);
                    }
                });
    }

    private void stopCamera() {
        releaseCamera();
    }

    private void releaseCamera() {
        running = false;
        if (imageAnalysis != null) imageAnalysis.clearAnalyzer();
        if (cameraProvider != null) {
            try {
                if (preview != null && imageCapture != null && imageAnalysis != null) {
                    cameraProvider.unbind(preview, imageCapture, imageAnalysis);
                }
            } catch (Exception ignored) {}
        }
        cameraProvider = null;
        if (cameraLifecycleOwner != null) {
            try { cameraLifecycleOwner.registry.handleLifecycleEvent(Lifecycle.Event.ON_PAUSE); } catch (Exception ignored) {}
            try { cameraLifecycleOwner.registry.handleLifecycleEvent(Lifecycle.Event.ON_STOP); } catch (Exception ignored) {}
            try { cameraLifecycleOwner.registry.handleLifecycleEvent(Lifecycle.Event.ON_DESTROY); } catch (Exception ignored) {}
        }
        cameraLifecycleOwner = null;
        synchronized (this) {
            if (landmarker != null) {
                try { landmarker.close(); } catch (Exception ignored) {}
                landmarker = null;
            }
        }
        if (analysisExecutor != null) {
            analysisExecutor.shutdownNow();
            try { analysisExecutor.awaitTermination(500, TimeUnit.MILLISECONDS); } catch (InterruptedException ignored) {
                Thread.currentThread().interrupt();
            }
            analysisExecutor = null;
        }
        if (previewSurface != null) {
            try { previewSurface.release(); } catch (Exception ignored) {}
            previewSurface = null;
        }
        if (textureEntry != null) {
            try { textureEntry.release(); } catch (Exception ignored) {}
            textureEntry = null;
        }
        preview = null;
        imageCapture = null;
        imageAnalysis = null;
    }

    @Override public void onListen(Object arguments, EventChannel.EventSink events) { eventSink = events; }
    @Override public void onCancel(Object arguments) { eventSink = null; }
    @Override public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
        activity = binding.getActivity();
        binding.addRequestPermissionsResultListener(this::onRequestPermissionsResult);
    }
    @Override public void onDetachedFromActivityForConfigChanges() { stopCamera(); activity = null; }
    @Override public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
        activity = binding.getActivity();
        binding.addRequestPermissionsResultListener(this::onRequestPermissionsResult);
    }
    @Override public void onDetachedFromActivity() { stopCamera(); activity = null; }
    @Override public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        stopCamera();
        if (methodChannel != null) methodChannel.setMethodCallHandler(null);
        if (eventChannel != null) eventChannel.setStreamHandler(null);
        methodChannel = null; eventChannel = null; pluginBinding = null; appContext = null;
    }

    private static final class CameraLifecycleOwner implements LifecycleOwner {
        final LifecycleRegistry registry = new LifecycleRegistry(this);
        @NonNull @Override public Lifecycle getLifecycle() { return registry; }
    }
}
