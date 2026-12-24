package io.vexelith.engine.core;

public final class EngineCamera {
    private static final long START_NANOS = System.nanoTime();
    private static float trauma;
    private static float pitchOffset;
    private static float yawOffset;

    private EngineCamera() {}

    public static void addTrauma(float amount) {
        trauma = Math.clamp(trauma + amount, 0.0f, 1.0f);
    }

    public static void update(float deltaTime) {
        if (trauma <= 0.0001f) {
            pitchOffset = 0.0f;
            yawOffset = 0.0f;
            return;
        }

        float intensity = trauma * trauma;
        float elapsedTime = ((System.nanoTime() - START_NANOS) * 1.0e-9f) * 28.0f;

        pitchOffset = (float) Math.sin(elapsedTime * 1.3f) * intensity * 1.4f;
        yawOffset = (float) Math.cos(elapsedTime * 1.7f) * intensity * 1.4f;
        trauma = Math.max(0.0f, trauma - deltaTime * 1.6f);
    }

    public static float pitchOffset() {
        return pitchOffset;
    }

    public static float yawOffset() {
        return yawOffset;
    }
}