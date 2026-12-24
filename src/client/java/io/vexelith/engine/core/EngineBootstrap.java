package io.vexelith.engine.core;

import com.mojang.blaze3d.platform.InputConstants;
import io.vexelith.engine.render.ShaderEnginePipeline;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientTickEvents;
import net.fabricmc.fabric.api.client.keymapping.v1.KeyMappingHelper;
import net.minecraft.client.KeyMapping;
import net.minecraft.network.chat.Component;

public final class EngineBootstrap {
    private static boolean initialized;
    private static KeyMapping cyclePresetKey;

    private EngineBootstrap() {}

    public static void init(String namespace) {
        if (initialized) return;
        initialized = true;
        ShaderEnginePipeline.init(namespace);

        cyclePresetKey = KeyMappingHelper.registerKeyMapping(new KeyMapping(
            "key.vexelith_engine.cycle_preset",
            InputConstants.KEY_K,
            KeyMapping.Category.MISC
        ));

        ClientTickEvents.END_CLIENT_TICK.register(client -> {
            EngineCamera.update(0.05f);
            while (cyclePresetKey.consumeClick()) {
                if (client.player != null) {
                    ShaderEnginePipeline.Preset preset = ShaderEnginePipeline.cyclePreset();
                    String msg = ShaderEnginePipeline.isIrisYielding()
                        ? "\u00A76[Vexelith Engine] \u00A7eYielding to active Iris shaderpack"
                        : "\u00A76Vexelith Engine: \u00A7b" + preset.label();
                    client.player.sendSystemMessage(Component.literal(msg));
                }
            }
            ShaderEnginePipeline.tick(client);
        });
    }
}