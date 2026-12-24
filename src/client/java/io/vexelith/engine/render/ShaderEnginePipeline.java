package io.vexelith.engine.render;

import java.lang.reflect.Method;
import net.fabricmc.loader.api.FabricLoader;
import net.minecraft.client.Minecraft;
import net.minecraft.client.renderer.GameRenderer;
import net.minecraft.core.registries.BuiltInRegistries;
import net.minecraft.resources.Identifier;
import net.minecraft.world.item.ItemStack;

public final class ShaderEnginePipeline {
    public enum Preset {
        REALISTIC_ULTRA("Realistic Ultra", 0.50),
        COSMIC_ASTRAL("Cosmic Astral", 1.00),
        CRIMSON_ECLIPSE("Crimson Eclipse", 1.50),
        APOTHEOSIS("Apotheosis Ultra", 2.00),
        OFF("Off", 0.00);

        private final String label;
        private final double signal;

        Preset(String label, double signal) {
            this.label = label;
            this.signal = signal;
        }

        public String label() { return label; }
        public double signal() { return signal; }

        public Preset next() {
            Preset[] values = values();
            return values[(ordinal() + 1) % values.length];
        }
    }

    private static final Identifier DEFAULT_POST = Identifier.withDefaultNamespace("end_of_frame");
    private static Identifier postEffectId;
    private static Preset selectedPreset = Preset.REALISTIC_ULTRA;
    private static boolean externalShaderActive;
    private static int irisCheckCooldown;

    private static int heldLightType;
    private static float smoothedRain;
    private static boolean underwater;

    private ShaderEnginePipeline() {}

    public static void init(String namespace) {
        postEffectId = Identifier.fromNamespaceAndPath(namespace, "vexelith_post");
    }

    public static Preset selectedPreset() {
        return selectedPreset;
    }

    public static void setPreset(Preset preset) {
        selectedPreset = preset;
    }

    public static Preset activePreset() {
        return externalShaderActive ? Preset.OFF : selectedPreset;
    }

    public static Preset cyclePreset() {
        selectedPreset = selectedPreset.next();
        return activePreset();
    }

    public static boolean isIrisYielding() {
        return externalShaderActive;
    }

    public static double encodedUniformSignal() {
        Preset preset = activePreset();
        if (preset == Preset.OFF) return 0.0;

        int rainSteps = Math.round(smoothedRain * 7.0f);
        int lightBits = ((heldLightType & 7) * 64);
        int waterBit  = underwater ? 512 : 0;
        int cloudBit  = 0;
        return preset.signal() + (rainSteps * 4.0) + lightBits + waterBit + cloudBit;
    }

    public static void tick(Minecraft client) {
        if (--irisCheckCooldown <= 0) {
            externalShaderActive = detectExternalIrisPack();
            irisCheckCooldown = 20;
        }

        if (client.level != null && client.player != null) {
            float targetRain = client.level.isRaining() ? 1.0f : 0.0f;
            float rate = targetRain > smoothedRain ? 0.015f : 0.006f;
            smoothedRain += (targetRain - smoothedRain) * rate;
            underwater = client.player.isUnderWater();
            heldLightType = resolveHeldLight(client.player.getMainHandItem(), client.player.getOffhandItem());
        } else {
            smoothedRain = 0.0f;
            underwater = false;
            heldLightType = 0;
        }

        if (postEffectId == null || client.level == null || activePreset() == Preset.OFF) {
            GameRenderer.END_OF_FRAME_POST_EFFECT = DEFAULT_POST;
            return;
        }
        GameRenderer.END_OF_FRAME_POST_EFFECT = postEffectId;
    }

    private static int resolveHeldLight(ItemStack main, ItemStack off) {
        return Math.max(classifyItem(main), classifyItem(off));
    }

    private static int classifyItem(ItemStack stack) {
        if (stack == null || stack.isEmpty()) return 0;
        String path = BuiltInRegistries.ITEM.getKey(stack.getItem()).getPath();
        if (path.contains("soul_lantern") || path.contains("sea_lantern") || path.contains("prismarine")) {
            return 5;
        }
        if (path.contains("soul_") || path.contains("glow_lichen")) {
            return 2;
        }
        if (path.contains("amethyst") || path.contains("end_rod") || path.contains("crying_obsidian")) {
            return 3;
        }
        if (path.contains("glowstone") || path.contains("shroomlight") || path.contains("lava") || path.contains("magma") || path.contains("blaze")) {
            return 4;
        }
        if (path.contains("torch") || path.contains("lantern") || path.contains("jack_o_lantern") || path.contains("campfire")) {
            return 1;
        }
        return 0;
    }

    private static boolean detectExternalIrisPack() {
        if (!FabricLoader.getInstance().isModLoaded("iris")) return false;
        try {
            Class<?> irisApi = Class.forName("net.irisshaders.iris.api.v0.IrisApi");
            Object instance = irisApi.getMethod("getInstance").invoke(null);
            Method check = irisApi.getMethod("isShaderPackInUse");
            return Boolean.TRUE.equals(check.invoke(instance));
        } catch (ReflectiveOperationException ignored) {
            return false;
        }
    }
}