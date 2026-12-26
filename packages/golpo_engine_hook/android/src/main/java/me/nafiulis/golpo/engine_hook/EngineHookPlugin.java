package me.nafiulis.golpo.engine_hook;

import android.content.Context;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.BinaryMessenger;

/**
 * Hands every Flutter engine to the app's {@link android.app.Application}
 * when it implements {@link Registrar}, so the app's own platform channels
 * exist on every engine: the activity's, and the one audio_service starts
 * without an activity when the media service wakes a killed app (PLY-604).
 * Flutter registers each plugin on each engine it creates, before the engine
 * runs Dart code, which an activity's {@code configureFlutterEngine} cannot
 * do for an engine that has no activity.
 */
public final class EngineHookPlugin implements FlutterPlugin {
    /** Implemented by the app's Application: registers its channels. */
    public interface Registrar {
        /** Registers the app's channels on an engine's messenger. */
        void registerEngineChannels(BinaryMessenger messenger);

        /** The engine of this messenger is being destroyed: its listeners are gone. */
        default void unregisterEngineChannels(BinaryMessenger messenger) {}
    }

    @Override
    public void onAttachedToEngine(FlutterPluginBinding binding) {
        Context app = binding.getApplicationContext();
        if (app instanceof Registrar) {
            ((Registrar) app).registerEngineChannels(binding.getBinaryMessenger());
        }
    }

    @Override
    public void onDetachedFromEngine(FlutterPluginBinding binding) {
        Context app = binding.getApplicationContext();
        if (app instanceof Registrar) {
            ((Registrar) app).unregisterEngineChannels(binding.getBinaryMessenger());
        }
    }
}
