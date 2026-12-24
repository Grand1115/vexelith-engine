package com.vexelithengine.client.mixin;

import io.vexelith.engine.render.ShaderEnginePipeline;
import net.minecraft.client.renderer.GlobalSettingsUniform;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.ModifyVariable;

@Mixin(GlobalSettingsUniform.class)
public abstract class ShaderModeUniformMixin {
    @ModifyVariable(method = "update", at = @At("HEAD"), argsOnly = true, ordinal = 0)
    private double vexelith$encodeEngineState(double originalGlintAlpha) {
        return ShaderEnginePipeline.encodedUniformSignal();
    }
}