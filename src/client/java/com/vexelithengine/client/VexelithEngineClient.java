package com.vexelithengine.client;

import io.vexelith.engine.core.EngineBootstrap;
import net.fabricmc.api.ClientModInitializer;

public final class VexelithEngineClient implements ClientModInitializer {

    @Override
    public void onInitializeClient() {
        EngineBootstrap.init("vexelith_engine");
    }
}