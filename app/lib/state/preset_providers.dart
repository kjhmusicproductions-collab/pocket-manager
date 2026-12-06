import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../device/cfw_preset_session.dart';
import '../device/cfw_version_marker.dart';
import '../device/device_service.dart';
import '../device/firmware_profile.dart';
import '../device/preset_session.dart';
import '../model/cfw_studio_models.dart';
import '../model/chain_order.dart';
import '../model/data_assets.dart';
import '../model/decoded_preset_state.dart';
import '../model/effect_parameter.dart';
import '../model/footswitch_assignment.dart';
import '../model/footswitch_state.dart';
import '../model/global_settings.dart';
import '../model/preset_naming.dart';
import '../model/preset_ref.dart';
import '../protocol/cfw_live_frames.dart';
import '../protocol/cfw_preset_data.dart';
import '../protocol/footswitch_frame.dart';
import '../protocol/global_setting_writer.dart';
import '../protocol/global_settings_decoder.dart';
import '../protocol/name_dump_decoder.dart';
import '../protocol/param_value_key.dart';
import '../protocol/parameter_values_decoder.dart';
import '../protocol/preset_field_frame.dart';
import '../protocol/preset_name_codec.dart';
import '../protocol/preset_state_decoder.dart';
import '../protocol/selected_effects_decoder.dart';
import 'data_providers.dart';
import 'device_providers.dart';
import 'edit_providers.dart'; // selectedModuleProvider (reset by setAmpMode)
import 'names_providers.dart';
import 'preset_storage.dart';
import 'preset_workflows.dart';

/// The last preset successfully loaded onto the device.
final currentPresetProvider = StateProvider<PresetRef?>((ref) => null);

/// The pedal can report no stored Scene data for presets with on/off overrides.
final _studioSceneEditProvider = StateProvider<CfwStudioSceneEdit?>((ref) {
  ref.watch(currentPresetProvider);
  ref.watch(connectionStateProvider);
  ref.watch(deviceServiceProvider);
  return null;
});

/// The decoded state (modules/order/volume) of the current preset, if fetched.
final currentPresetStateProvider = StateProvider<DecodedPresetState?>(
  (ref) => null,
);

/// The selected effect fxId per module of the current preset (moduleId -> fxId).
final currentSelectedEffectsProvider = StateProvider<Map<int, int>>(
  (ref) => const {},
);

/// Decoded parameter values of the current preset: moduleId -> algId -> value.
final currentParametersProvider = StateProvider<Map<int, Map<int, num>>>(
  (ref) => const {},
);

/// Human-readable result of the last load attempt (for the UI).
final presetLoadStatusProvider = StateProvider<String?>((ref) => null);

/// Import-upload progress (NAM/clone or IR) as a 0..1 fraction for the progress
/// modal; null during an indeterminate phase (e.g. NAM conversion). The two
/// imports never run concurrently (both gate on [presetLoadingProvider]).
final importProgressProvider = StateProvider<double?>((ref) => null);

/// True while a preset load is in flight — used to serialize loads (the wire
/// ACK carries no correlation id, so overlapping loads could cross-complete).
final presetLoadingProvider = StateProvider<bool>((ref) => false);

/// True once the current preset has unsaved edits (the `*` marker).
final presetModifiedProvider = StateProvider<bool>((ref) => false);

final livePresetControlsProvider = Provider<bool>(
  (ref) =>
      canWriteCompletePreset(ref.watch(firmwareProfileProvider)) ||
      ref.watch(cfw115SessionProvider),
);

bool _canEditLivePreset(WidgetRef ref) {
  if (ref.read(livePresetControlsProvider)) return true;
  return _canEditPreset(ref);
}

bool _canEditPreset(WidgetRef ref) {
  final firmware = ref.read(firmwareProfileProvider);
  if (canWriteCompletePreset(firmware)) return true;
  ref.read(presetLoadStatusProvider.notifier).state =
      completePresetWriteBlockReason(firmware);
  return false;
}

/// Imported name is an edit draft; never rename a stored slot before saving.
final presetDraftNameProvider = StateProvider<String?>((ref) => null);

class PresetOriginalValues {
  PresetOriginalValues(
    this.volume,
    this.bpm,
    Map<int, int> effects,
    Map<int, Map<int, num>> values,
  ) : effects = Map.unmodifiable(effects),
      parameters = Map.unmodifiable({
        for (final e in values.entries)
          e.key: Map<int, num>.unmodifiable(e.value),
      });
  final int volume, bpm;
  final Map<int, int> effects;
  final Map<int, Map<int, num>> parameters;
}

final presetOriginalValuesProvider = StateProvider<PresetOriginalValues?>(
  (_) => null,
);

void rememberPresetOriginalValues(WidgetRef ref) {
  final state = ref.read(currentPresetStateProvider);
  if (state == null) return;
  ref.read(presetOriginalValuesProvider.notifier).state = PresetOriginalValues(
    state.presetVolume,
    state.presetBpm,
    ref.read(currentSelectedEffectsProvider),
    ref.read(currentParametersProvider),
  );
}

/// Loads [preset] onto the device: send its `0403` frame, await the ACK.
/// Called from the UI, so it takes a [WidgetRef]. Ignores taps while a load is
/// already in flight.
Future<void> loadPreset(WidgetRef ref, PresetRef preset) async {
  if (ref.read(presetLoadingProvider)) return;

  void status(String s) =>
      ref.read(presetLoadStatusProvider.notifier).state = s;

  final dataAsync = ref.read(dataAssetsProvider);
  final data = dataAsync.valueOrNull;

  if (data == null) {
    status(dataAsync.hasError ? 'data load failed' : 'data still loading…');

    return;
  }

  final frame = data.commands.presetSelect(preset.bank, preset.number);

  if (frame == null) {
    status('no command for ${preset.label}');

    return;
  }

  ref.read(presetLoadingProvider.notifier).state = true;

  try {
    final service = ref.read(deviceServiceProvider);
    final ok = await service.sendAndAwaitAck(frame);

    if (ok) {
      ref.read(currentPresetProvider.notifier).state = preset;
      ref.read(_studioSceneEditProvider.notifier).state = null;
      ref.read(presetDraftNameProvider.notifier).state = null;
      ref.read(presetOriginalValuesProvider.notifier).state = null;
      ref.read(presetModifiedProvider.notifier).state = false;
      status('loaded ${preset.label}');
      await refreshDecodedState(ref); // fetch + decode the preset's content
    } else {
      status('${preset.label}: no ACK (timeout)');
    }
  } catch (e) {
    status('${preset.label}: send failed — $e');
  } finally {
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

/// Re-reads the current preset state from the device and refreshes the decoded
/// providers (state / selected effects / params). Best-effort; clears on failure.
final decodedRefreshesProvider = StateProvider<int>((_) => 0);
final _decodedRefreshRevisionProvider = StateProvider<int>((_) => 0);

Future<void> refreshDecodedState(WidgetRef ref) async {
  final revision = ++ref.read(_decodedRefreshRevisionProvider.notifier).state;
  final preset = ref.read(currentPresetProvider);
  final session = ref.read(deviceServiceProvider);
  final epoch = session.connectionEpoch;
  bool current() =>
      ref.context.mounted &&
      ref.read(_decodedRefreshRevisionProvider) == revision &&
      ref.read(currentPresetProvider) == preset &&
      identical(ref.read(deviceServiceProvider), session) &&
      session.connectionEpoch == epoch;
  final data = ref.read(dataAssetsProvider).valueOrNull;

  if (data == null) return;

  final service = ref.read(deviceServiceProvider);
  ref.read(decodedRefreshesProvider.notifier).state++;

  void clear() {
    if (!current()) return;
    ref.read(presetLoadStatusProvider.notifier).state =
        'Preset read unavailable · retrying while connected';
    ref.read(currentPresetStateProvider.notifier).state = null;
    ref.read(currentSelectedEffectsProvider.notifier).state = const {};
    ref.read(currentParametersProvider.notifier).state = const {};
  }

  try {
    // The reassembled state dump can lag under connect-time contention (it
    // queues behind the ~50-packet name dump), so a single 1s window often
    // times out spuriously and clears the editor to "no decoded effect".
    // Retry a few times with a wider window before giving up.
    String? dumpHex;

    for (var attempt = 0; attempt < 3 && dumpHex == null; attempt++) {
      if (!current()) return;
      dumpHex = await service.requestStateDump(
        timeout: const Duration(seconds: 3),
      );
      if (!current()) return;
    }

    if (dumpHex == null) {
      clear();

      return;
    }

    applyDecodedDump(ref, data, dumpHex);
  } catch (_) {
    clear();
  } finally {
    if (ref.context.mounted) {
      ref.read(decodedRefreshesProvider.notifier).state--;
    }
  }
}

/// Decodes a preset-state dump [dumpHex] and stores it into the decoded-state
/// providers. Shared by [refreshDecodedState] (solicited) and the hardware-sync
/// handler (unsolicited device broadcast).
void applyDecodedDump(WidgetRef ref, DataAssets data, String dumpHex) {
  final selected = {...SelectedEffectsDecoder(data.signatures).decode(dumpHex)};
  final studioValues = <int, Map<int, num>>{};
  if (ref.read(cfw115SessionProvider)) {
    CfwPresetData? live;
    try {
      live = CfwPresetData.fromLive(dumpHex);
    } on FormatException {
      // Keep the existing legacy decoder for devices that send shorter dumps.
    }
    if (live != null) {
      for (final model in cfwStudioModels.values) {
        if (live.modelAt(model.module) != model.wireId) continue;
        selected[model.module] = model.definition.id;
        studioValues[model.module] = {
          for (final parameter in model.definition.params)
            if (live.parameterAt(model.module, parameter.algId) case final value
                when value.isFinite)
              parameter.algId: value == value.round() ? value.round() : value,
        };
      }
    }
  }
  final decoded = PresetStateDecoder(data.modules).decode(dumpHex);
  final editor = ref.read(selectedModuleProvider);
  if (decoded != null) {
    if (editor == 9 && !decoded.isCloneMode) {
      ref.read(selectedModuleProvider.notifier).state = 3;
    } else if (editor == 3 && decoded.isCloneMode) {
      ref.read(selectedModuleProvider.notifier).state = 9;
    }
  }
  ref.read(currentPresetStateProvider.notifier).state = decoded;
  ref.read(currentSelectedEffectsProvider.notifier).state = selected;
  ref.read(currentParametersProvider.notifier).state = {
    ...ParameterValuesDecoder(
      data.parameters,
    ).decode(dumpHex, selected, data.effects),
    ...studioValues,
  };
  if (ref.read(presetOriginalValuesProvider) == null &&
      !ref.read(presetModifiedProvider) &&
      ref.read(currentPresetProvider) != null) {
    rememberPresetOriginalValues(ref);
  }
}

/// Fetches the pedal's stored preset + User-Profile + User-IR names in the
/// background and populates [presetNamesProvider] / [userNamesProvider].
/// Best-effort: any request that times out or throws is skipped without
/// disturbing the others or the connect flow. Serialized against other device
/// reads by the service's IO gate, so it is safe to fire unawaited right after
/// connect. Not a preset edit — never sets [presetModifiedProvider].
Future<void> refreshNames(WidgetRef ref) async {
  // Wait for the data tables (the character map) to load: on startup
  // auto-connect this can run before DataAssets.load() resolves, and reading
  // `valueOrNull` too early would skip the entire names fetch (never retried,
  // so names would stay blank until a manual reconnect). Fired unawaited from
  // connectAndSync, so awaiting the load here is safe.
  final DataAssets data;

  try {
    data = await ref.read(dataAssetsProvider.future);
  } catch (_) {
    return; // assets failed to load — nothing to decode against
  }

  final service = ref.read(deviceServiceProvider);
  final epoch = service.connectionEpoch;
  final firmware = ref.read(firmwareProfileProvider);
  final chars = data.characters;

  bool currentConnection() =>
      ref.context.mounted &&
      identical(service, ref.read(deviceServiceProvider)) &&
      service.connectionEpoch == epoch &&
      firmware == ref.read(firmwareProfileProvider);

  // The preset-names dump is large (~50 USB packets); a single 2s read can time
  // out under connect-time contention, leaving names blank. Retry a few times
  // with a longer timeout. Only replace on a non-empty decode so a flaky fetch
  // can't wipe already-good names; best-effort, so a persistent failure is
  // harmless.
  for (var attempt = 0; attempt < 3; attempt++) {
    try {
      final dump = await service.requestPresetNames(
        timeout: const Duration(seconds: 4),
      );

      if (!currentConnection()) return;
      if (dump != null) {
        final decoded = decodePresetNames(dump, chars);

        if (decoded.isNotEmpty) {
          ref.read(presetNamesProvider.notifier).state = decoded;
          break;
        }
      }
    } catch (_) {
      // best-effort; try again
    }
  }

  // CFW media names come from the ten-slot manager reads. The stock replies
  // can contain shortened names and cannot replace verified full names.
  if (!currentConnection() || ref.read(cfw115SessionProvider)) return;
  final userNames = <int, String>{};

  try {
    final dump = await service.requestUserNames(
      DeviceService.cloneNamesRequest,
    );

    if (dump != null) {
      final names = decodeUserNames(
        dump,
        chars,
        fallbackPrefix: 'User Profile',
      );

      for (final (i, name) in names.indexed) {
        userNames[901 + i] = name;
      }
    }
  } catch (_) {
    // best-effort
  }

  try {
    final dump = await service.requestUserNames(DeviceService.irNamesRequest);

    if (dump != null) {
      final names = decodeUserNames(dump, chars, fallbackPrefix: 'User IR');

      for (final (i, name) in names.indexed) {
        userNames[416 + i] = name;
      }
    }
  } catch (_) {
    // best-effort
  }

  if (currentConnection() && !ref.read(cfw115SessionProvider)) {
    ref
        .read(userNamesProvider.notifier)
        .update((latest) => {...latest, ...userNames});
  }
}

/// Re-reads just the User-IR slot names (416–420) and updates
/// [userNamesProvider]. Faster than [refreshNames] after an IR upload/rename/
/// clear — it skips the large preset-names dump. Best-effort.
Future<void> refreshIrNames(WidgetRef ref) async {
  final DataAssets data;

  try {
    data = await ref.read(dataAssetsProvider.future);
  } catch (_) {
    return;
  }

  try {
    final dump = await ref
        .read(deviceServiceProvider)
        .requestUserNames(DeviceService.irNamesRequest);

    if (dump == null) return;

    final names = decodeUserNames(
      dump,
      data.characters,
      fallbackPrefix: 'User IR',
    );

    final userNames = {...ref.read(userNamesProvider)};

    for (final (i, name) in names.indexed) {
      userNames[416 + i] = name;
    }

    ref.read(userNamesProvider.notifier).state = userNames;
  } catch (_) {
    // best-effort
  }
}

/// Re-reads just the User-Profile / clone slot names (901–905) and updates
/// [userNamesProvider]. The clone analogue of [refreshIrNames] — used before/
/// after a clone upload (`020204`). Best-effort.
Future<void> refreshCloneNames(WidgetRef ref) async {
  final DataAssets data;

  try {
    data = await ref.read(dataAssetsProvider.future);
  } catch (_) {
    return;
  }

  try {
    final dump = await ref
        .read(deviceServiceProvider)
        .requestUserNames(DeviceService.cloneNamesRequest);

    if (dump == null) return;

    final names = decodeUserNames(
      dump,
      data.characters,
      fallbackPrefix: 'User Profile',
    );

    final userNames = {...ref.read(userNamesProvider)};

    for (final (i, name) in names.indexed) {
      userNames[901 + i] = name;
    }

    ref.read(userNamesProvider.notifier).state = userNames;
  } catch (_) {
    // best-effort
  }
}

/// Changes [moduleId]'s effect to [effectId] (`0407`), then re-reads state
/// (the new effect has different params).
Future<void> setEffectType(WidgetRef ref, int moduleId, int effectId) async {
  if (!_canEditLivePreset(ref)) return;
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  final data = ref.read(dataAssetsProvider).valueOrNull;

  if (data == null) return;

  final cfw = ref.read(cfw115SessionProvider);
  final studio = cfwStudioModels[effectId];
  if (studio != null && (!cfw || studio.module != moduleId)) return;
  final currentEffect = ref.read(currentSelectedEffectsProvider)[moduleId];
  final fromStudio = cfwStudioModels.containsKey(currentEffect);
  final cfwFrame = cfw ? (cfw115EffectFrames[moduleId]?[effectId]) : null;
  final frame = studio != null
      ? buildCfwEffectFrame(moduleId, studio.wireId)
      : cfwFrame ?? data.commands.effectType(moduleId, effectId);

  if (frame == null) return;
  if (cfw && (studio != null || fromStudio)) {
    final preset = ref.read(currentPresetProvider);
    if (preset == null || currentEffect == effectId) return;
    final service = ref.read(deviceServiceProvider);
    final epoch = service.connectionEpoch;
    final busy = ref.read(presetLoadingProvider.notifier)..state = true;
    final status = ref.read(presetLoadStatusProvider.notifier);
    final sceneEdit = ref.read(_studioSceneEditProvider.notifier);
    try {
      final migrated =
          await CfwPresetSession(
            service,
            data.commands,
            PresetNameCodec(data.characters),
          ).selectStudioEffect(
            preset,
            moduleId,
            frame,
            previousEdit: sceneEdit.state,
            rememberEdit: (edit) => sceneEdit.state = edit,
          );
      if (!ref.context.mounted ||
          service.connectionEpoch != epoch ||
          ref.read(currentPresetProvider) != preset ||
          !identical(ref.read(deviceServiceProvider), service)) {
        return;
      }
      ref.read(presetModifiedProvider.notifier).state = true;
      await refreshDecodedState(ref);
      if (!ref.context.mounted ||
          service.connectionEpoch != epoch ||
          ref.read(currentPresetProvider) != preset) {
        return;
      }
      if (ref.read(currentSelectedEffectsProvider)[moduleId] != effectId) {
        status.state = 'Could not verify the effect selection on the pedal.';
      } else {
        status.state = migrated
            ? 'Studio Delay selected. Scene Mix, Feedback, Time and Sync preserved.'
            : 'Selected ${data.effects.byId(effectId)?.name ?? 'effect'}';
      }
    } catch (error) {
      if (ref.context.mounted) status.state = '$error';
    } finally {
      busy.state = false;
    }
    return;
  }

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
  } catch (e) {
    ref.read(presetLoadStatusProvider.notifier).state = 'edit failed: $e';

    return;
  }

  ref.read(presetModifiedProvider.notifier).state = true;
  await Future<void>.delayed(const Duration(milliseconds: 300));
  await refreshDecodedState(ref);
}

/// Turns [moduleId] on/off (`0409`), optimistically updating the module state.
Future<void> toggleModule(WidgetRef ref, int moduleId, bool isOn) async {
  if (!ref.read(connectionStateProvider)) return;
  final firmware = ref.read(firmwareProfileProvider);
  if (!supportsConnectedLiveControl(firmware)) {
    ref.read(presetLoadStatusProvider.notifier).state =
        'Confirm the installed firmware in Settings before toggling a block.';
    return;
  }
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  final data = ref.read(dataAssetsProvider).valueOrNull;

  if (data == null) return;

  final frame = isOn
      ? data.commands.moduleOn(moduleId)
      : data.commands.moduleOff(moduleId);

  if (frame == null) return;

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
  } catch (e) {
    ref.read(presetLoadStatusProvider.notifier).state = 'edit failed: $e';

    return;
  }

  final st = ref.read(currentPresetStateProvider);
  final name = data.modules.nameOf(moduleId);

  if (st != null && name != null) {
    ref.read(currentPresetStateProvider.notifier).state = st.copyWith(
      moduleStates: {...st.moduleStates, name: isOn},
    );
  }

  ref.read(presetModifiedProvider.notifier).state = true;
}

/// Reorders the signal chain (`0404`) to [newGroups] (collapsed 6-group form,
/// e.g. from a drag), optimistically updating `chainOrder`. No-op mid-load.
Future<void> reorderChain(WidgetRef ref, List<List<String>> newGroups) async {
  if (!_canEditPreset(ref)) return;
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  final data = ref.read(dataAssetsProvider).valueOrNull;

  if (data == null) return;

  final order = flattenChain(newGroups);
  final frame = data.commands.chainOrderCommand(chainKey(newGroups));

  if (frame == null) {
    ref.read(presetLoadStatusProvider.notifier).state = 'reorder unavailable';

    return;
  }

  // Apply the optimistic order BEFORE sending: reorder replaces the whole
  // chainOrder, and the next drag derives its groups from this state, so a
  // rapid follow-up drag must build on the new order, not a stale one. On a
  // send failure the shown order self-heals on the next preset (re)load.
  final st = ref.read(currentPresetStateProvider);

  if (st != null) {
    ref.read(currentPresetStateProvider.notifier).state = st.copyWith(
      chainOrder: order,
    );
  }

  ref.read(presetModifiedProvider.notifier).state = true;

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
  } catch (e) {
    ref.read(presetLoadStatusProvider.notifier).state = 'edit failed: $e';
  }
}

/// Sets [moduleId]/[algId] to [value] on the device (`0408`). Optimistically
/// updates the decoded-params provider and marks the preset modified. Does
/// nothing if the value has no command in the table.
Future<void> setParameter(
  WidgetRef ref,
  int moduleId,
  int algId,
  num value,
) async {
  if (!_canEditLivePreset(ref)) return;
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  final data = ref.read(dataAssetsProvider).valueOrNull;

  if (data == null) return;

  final cfw = ref.read(cfw115SessionProvider);
  final effect = ref.read(currentSelectedEffectsProvider)[moduleId];
  final studio = cfwStudioModels[effect];
  final values =
      ref.read(currentParametersProvider)[moduleId] ?? const <int, num>{};
  EffectParameter? parameter;
  if (cfw) {
    parameter = data.effects
        .byId(effect ?? -1)
        ?.params
        .where((p) => p.algId == algId)
        .firstOrNull;
    if (parameter == null || !values.containsKey(algId)) return;
  }
  if (studio != null &&
      (!cfw ||
          studio.module != moduleId ||
          !acceptsStudioValue(parameter!, value, values))) {
    return;
  }
  final key = formatParamValueKey(value);
  final frame = studio != null
      ? buildCfwParameterFrame(moduleId, algId, value)
      : (cfw ? cfw115ParameterFrames[(moduleId, algId, key)] : null) ??
            data.commands.parameterCommand(moduleId, algId, key);

  if (frame == null) return;

  final service = ref.read(deviceServiceProvider);
  final epoch = service.connectionEpoch;
  final preset = ref.read(currentPresetProvider);
  // The pedal can change Time when Sync switches its unit from ms to a note.
  final changesTimeUnit =
      effect == 751 &&
      algId == 7 &&
      ((values[7]!.toInt() ^ value.toInt()) & 2) != 0;
  final busy = changesTimeUnit
      ? (ref.read(presetLoadingProvider.notifier)..state = true)
      : null;
  bool samePreset() =>
      ref.context.mounted &&
      (!cfw ||
          (service.connectionEpoch == epoch &&
              identical(ref.read(deviceServiceProvider), service) &&
              ref.read(currentPresetProvider) == preset));
  try {
    await service.sendFrame(frame);
    if (!samePreset() ||
        (cfw && ref.read(currentSelectedEffectsProvider)[moduleId] != effect)) {
      return;
    }
    ref.read(presetModifiedProvider.notifier).state = true;
    if (changesTimeUnit) {
      await refreshDecodedState(ref);
      if (samePreset() &&
          (ref.read(currentSelectedEffectsProvider)[moduleId] != effect ||
              ref.read(currentParametersProvider)[moduleId]?[algId] != value)) {
        ref.read(presetLoadStatusProvider.notifier).state =
            'Could not verify Studio Delay Sync / Trail on the pedal.';
      }
    } else {
      final params = {...ref.read(currentParametersProvider)};
      params[moduleId] = {...?params[moduleId], algId: value};
      ref.read(currentParametersProvider.notifier).state = params;
    }
  } catch (error) {
    if (samePreset()) {
      ref.read(presetLoadStatusProvider.notifier).state = 'edit failed: $error';
    }
  } finally {
    busy?.state = false;
  }
}

/// Saves the current live edits to User slot [slot] (1–50) with [name]
/// (`040A`, flash write). Returns true on ACK; clears the modified marker and
/// makes the saved slot current. When saving to a *different* slot than the one
/// loaded (a "Save As"), also re-selects it on the device so the pedal's active
/// preset and the app agree. No-op mid-load or for an out-of-range slot.
/// Brackets its device I/O with [presetLoadingProvider] so it serializes
/// against loads/edits (the wire ACK carries no correlation id).
Future<bool> savePreset(WidgetRef ref, int slot, String name) async {
  final firmware = ref.read(firmwareProfileProvider);
  final cfw = ref.read(cfw115SessionProvider);
  if (!cfw && !canWriteCompletePreset(firmware)) {
    ref.read(presetLoadStatusProvider.notifier).state =
        completePresetWriteBlockReason(firmware);
    return false;
  }
  if (ref.read(presetLoadingProvider) || !ref.read(connectionStateProvider)) {
    return false;
  }
  final data = ref.read(dataAssetsProvider).valueOrNull;
  if (data == null || slot < 1 || slot > 50) return false;
  final status = ref.read(presetLoadStatusProvider.notifier);
  final codec = PresetNameCodec(data.characters);
  final normalized = normalizedPresetName(codec, name);
  if (normalized.isEmpty ||
      normalized != name.trim() ||
      name.trim().length > 10) {
    status.state = 'Use 1–10 supported characters for the device name';
    return false;
  }
  final target = PresetRef(.user, slot);
  if (cfw && ref.read(currentPresetProvider) != target) {
    status.state = 'CFW Save is available for the current User slot.';
    return false;
  }
  final busy = ref.read(presetLoadingProvider.notifier)..state = true;
  try {
    if (cfw) {
      final session = CfwPresetSession(
        ref.read(deviceServiceProvider),
        data.commands,
        codec,
      );
      final storage = await ref.read(presetStorageProvider.future);
      if (!ref.context.mounted) return false;
      await session.saveInPlace(
        slot,
        normalized,
        persistBackup: storage.journalCfw,
        sceneEdit: ref.read(_studioSceneEditProvider),
        verifyEdits: (live) {
          final effects = ref.read(currentSelectedEffectsProvider);
          final parameters = ref.read(currentParametersProvider);
          for (final model in cfwStudioModels.values) {
            final module = model.module;
            final editorMatches = effects[module] == model.definition.id;
            final pedalMatches = live.modelAt(module) == model.wireId;
            if (!editorMatches && !pedalMatches) continue;
            if (editorMatches != pedalMatches) {
              throw StateError(
                '${model.definition.name} did not match pedal readback. Reload the preset before saving.',
              );
            }
            for (final parameter in model.definition.params) {
              final id = parameter.algId;
              final expected = parameters[module]?[id];
              final actual = live.parameterAt(module, id);
              if (expected == null ||
                  !actual.isFinite ||
                  (actual - expected).abs() > 0.001) {
                throw StateError(
                  '${model.definition.name} ${parameter.name} did not match pedal readback.',
                );
              }
            }
          }
        },
        onProgress: (message) => status.state = message,
      );
    } else {
      final session = PresetSession(
        ref.read(deviceServiceProvider),
        data,
        ref.read(effectiveDeviceModelProvider),
      );
      final expected = await session.capture(normalized);
      status.state = 'Saving and verifying ${target.label}…';
      await writePresetTargets(ref, session, {slot: expected});
    }
    if (!ref.context.mounted) return false;
    final saved = PresetRef(.user, slot);
    if (cfw) ref.read(_studioSceneEditProvider.notifier).state = null;
    ref.read(currentPresetProvider.notifier).state = saved;
    ref.read(presetNamesProvider.notifier).state = {
      ...ref.read(presetNamesProvider),
      saved: normalized,
    };
    ref.read(presetDraftNameProvider.notifier).state = null;
    ref.read(presetModifiedProvider.notifier).state = false;
    ref.read(presetTabProvider.notifier).state = .user;
    ref.read(presetOriginalValuesProvider.notifier).state = null;
    await refreshDecodedState(ref);
    status.state = cfw
        ? 'Verified "$normalized" in ${saved.label} with its Scenes'
        : 'Verified "$normalized" in ${saved.label}';
    return true;
  } catch (e) {
    if (!ref.context.mounted) return false;
    ref.read(presetModifiedProvider.notifier).state = true;
    // Selection may have succeeded even if later readback failed: don't leave
    // an earlier slot highlighted as if the session were still synchronized.
    if (!cfw) ref.read(currentPresetProvider.notifier).state = null;
    status.state = 'Save could not be verified: $e';
    return false;
  } finally {
    busy.state = false;
  }
}

/// Device-global master volume (0–100). Starts at the pedal's default (75) and
/// is synced to the real device value by [refreshGlobalSettings] (on connect /
/// when the settings dialog opens); user edits via [setGlobalVolume].
final globalVolumeProvider = StateProvider<int>((ref) => 75);

/// Sets the current preset's volume (`0402`, 0–100), optimistically updating the
/// decoded state and marking the preset modified. No-op mid-load.
Future<void> setPresetVolume(WidgetRef ref, int value) async {
  if (!_canEditLivePreset(ref)) return;
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  final data = ref.read(dataAssetsProvider).valueOrNull;

  if (data == null) return;

  final frame = data.commands.globalCommand('presetVolume', value);

  if (frame == null) return;

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
  } catch (e) {
    ref.read(presetLoadStatusProvider.notifier).state = 'edit failed: $e';

    return;
  }

  final st = ref.read(currentPresetStateProvider);

  if (st != null) {
    ref.read(currentPresetStateProvider.notifier).state = st.copyWith(
      presetVolume: value,
    );
  }

  ref.read(presetModifiedProvider.notifier).state = true;
}

/// Preset BPM range exposed by the official app; the tempo every Sync-capable
/// effect follows. There is no global tempo — this lives on the preset.
const presetBpmMin = 40;
const presetBpmMax = 260;

/// Sets the current preset's BPM, optimistically updating the decoded state and
/// marking the preset modified. Unlike volume, BPM has no captured command —
/// the frame is synthesized (`0402` field 2, 16-bit LE). No-op mid-load.
Future<void> setPresetBpm(WidgetRef ref, int value) async {
  if (!_canEditLivePreset(ref)) return;
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  final bpm = value.clamp(presetBpmMin, presetBpmMax);
  final frame = PresetFieldFrame.build(
    field: PresetFieldFrame.bpmField,
    value: bpm,
  );

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
  } catch (e) {
    ref.read(presetLoadStatusProvider.notifier).state = 'edit failed: $e';

    return;
  }

  final st = ref.read(currentPresetStateProvider);

  if (st != null) {
    ref.read(currentPresetStateProvider.notifier).state = st.copyWith(
      presetBpm: bpm,
    );
  }

  ref.read(presetModifiedProvider.notifier).state = true;
}

/// Assigns [moduleId] to footswitch [assignment] (register `0x4D`, `11 4D`),
/// optimistically updating the decoded state and marking the preset modified.
/// Each `0x4D` write toggles ONE switch, so a radio None/FS1/FS2 change sends up
/// to two: turn the target switch on, then turn off whichever other switch this
/// module was on. A re-tap of the current assignment is a no-op. No-op mid-load.
Future<void> setModuleFootswitch(
  WidgetRef ref,
  int moduleId,
  FootswitchAssignment assignment,
) async {
  if (!_canEditPreset(ref)) return;
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  final bit = 1 << moduleId;

  // Skip a redundant re-tap: the segmented control fires onChanged even for the
  // already-active segment, and sending would needlessly flag the preset dirty.
  final decoded = ref.read(currentPresetStateProvider);
  final wasOnFs1 = ((decoded?.footswitchFs1Mask ?? 0) & bit) != 0;
  final wasOnFs2 = ((decoded?.footswitchFs2Mask ?? 0) & bit) != 0;
  final current = footswitchAssignmentOf(
    decoded?.footswitchFs1Mask ?? 0,
    decoded?.footswitchFs2Mask ?? 0,
    moduleId,
  );

  if (assignment == current) return;

  // Turn the chosen switch on, then clear whichever other switch was set.
  final frames = <String>[
    if (assignment == .fs1)
      FootswitchFrame.build(moduleId: moduleId, isFs2: false, isOn: true),
    if (assignment == .fs2)
      FootswitchFrame.build(moduleId: moduleId, isFs2: true, isOn: true),
    if (assignment != .fs1 && wasOnFs1)
      FootswitchFrame.build(moduleId: moduleId, isFs2: false, isOn: false),
    if (assignment != .fs2 && wasOnFs2)
      FootswitchFrame.build(moduleId: moduleId, isFs2: true, isOn: false),
  ];

  try {
    for (final frame in frames) {
      await ref.read(deviceServiceProvider).sendFrame(frame);
    }
  } catch (e) {
    ref.read(presetLoadStatusProvider.notifier).state = 'edit failed: $e';

    return;
  }

  final st = ref.read(currentPresetStateProvider);

  if (st != null) {
    final fs1 = assignment == .fs1
        ? st.footswitchFs1Mask | bit
        : st.footswitchFs1Mask & ~bit;

    final fs2 = assignment == .fs2
        ? st.footswitchFs2Mask | bit
        : st.footswitchFs2Mask & ~bit;

    ref.read(currentPresetStateProvider.notifier).state = st
        .withFootswitchMasks(fs1Mask: fs1, fs2Mask: fs2);
  }

  ref.read(presetModifiedProvider.notifier).state = true;
}

/// Sets the device-global master volume (`0101`, 0–100), optimistically updating
/// [globalVolumeProvider]. Not a preset edit — does not mark the preset
/// modified. No-op mid-load.
Future<void> setGlobalVolume(WidgetRef ref, int value) async {
  if (ref.read(masterVolumeLockProvider) != null) return;
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  ref.read(_globalEditAtProvider.notifier).state = DateTime.now();
  final data = ref.read(dataAssetsProvider).valueOrNull;

  if (data == null) return;

  final frame = data.commands.globalCommand('globalVolume', value);

  if (frame == null) return;

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
  } catch (e) {
    ref.read(presetLoadStatusProvider.notifier).state = 'edit failed: $e';

    return;
  }

  ref.read(globalVolumeProvider.notifier).state = value;
  // Keep the decoded-settings snapshot coherent with the master slider.
  final g = ref.read(globalSettingsProvider);

  if (g != null) {
    ref.read(globalSettingsProvider.notifier).state = g.copyWith(
      globalVolume: value,
    );
  }
}

/// The pedal's device-global settings, once read. Null until first fetched.
final globalSettingsProvider = StateProvider<GlobalSettings?>((ref) => null);

/// Session-only protection. A reconnect or transport change clears it; this
/// does not claim a firmware lock or survive without the app connection.
final masterVolumeLockProvider =
    StateProvider<({int volume, int epoch, Object source})?>((ref) {
      ref.watch(connectionStateProvider);
      ref.watch(deviceServiceProvider);
      return null;
    });

Future<void> toggleMasterVolumeLock(WidgetRef ref) async {
  if (ref.read(masterVolumeLockProvider) != null) {
    ref.read(masterVolumeLockProvider.notifier).state = null;
    return;
  }
  if (!ref.read(connectionStateProvider) || ref.read(presetLoadingProvider)) {
    return;
  }
  final service = ref.read(deviceServiceProvider);
  final epoch = service.connectionEpoch;
  ref.read(presetLoadingProvider.notifier).state = true;
  try {
    final dump = await service.requestGlobalSettings();
    final settings = dump == null
        ? null
        : const GlobalSettingsDecoder().decode(dump);
    if (!ref.context.mounted ||
        service.connectionEpoch != epoch ||
        !identical(service, ref.read(deviceServiceProvider)) ||
        !ref.read(connectionStateProvider)) {
      return;
    }
    if (settings == null ||
        settings.globalVolume < 0 ||
        settings.globalVolume > 100) {
      throw StateError('Could not read the real Master Volume');
    }
    ref.read(globalVolumeProvider.notifier).state = settings.globalVolume;
    ref.read(masterVolumeLockProvider.notifier).state = (
      volume: settings.globalVolume,
      epoch: epoch,
      source: service,
    );
    ref.read(presetLoadStatusProvider.notifier).state =
        'Master locked at ${settings.globalVolume}. Hardware changes are restored while this app stays connected.';
  } catch (e) {
    if (ref.context.mounted) {
      ref.read(presetLoadStatusProvider.notifier).state =
          'Master lock unavailable: $e';
    }
  } finally {
    if (ref.context.mounted) {
      ref.read(presetLoadingProvider.notifier).state = false;
    }
  }
}

Future<GlobalSettings> _enforceMasterLock(
  WidgetRef ref,
  GlobalSettings actual,
) async {
  final locked = ref.read(masterVolumeLockProvider);
  if (locked == null || locked.volume == actual.globalVolume) return actual;
  final service = ref.read(deviceServiceProvider);
  if (!ref.read(connectionStateProvider) ||
      service.connectionEpoch != locked.epoch ||
      !identical(service, locked.source)) {
    ref.read(masterVolumeLockProvider.notifier).state = null;
    return actual;
  }
  try {
    final frame = ref
        .read(dataAssetsProvider)
        .valueOrNull
        ?.commands
        .globalCommand('globalVolume', locked.volume);
    if (frame == null) throw StateError('Master Volume command unavailable');
    await service.sendFrame(frame);
    final reply = await service.requestGlobalSettings();
    final verified = reply == null
        ? null
        : const GlobalSettingsDecoder().decode(reply);
    if (!ref.context.mounted) return actual;
    if (ref.read(masterVolumeLockProvider) != locked) {
      return ref.read(globalSettingsProvider) ?? actual;
    }
    if (service.connectionEpoch != locked.epoch ||
        verified?.globalVolume != locked.volume) {
      throw StateError('Restored volume could not be verified');
    }
    ref.read(presetLoadStatusProvider.notifier).state =
        'Master lock restored ${locked.volume} after a hardware change';
    return verified!;
  } catch (e) {
    if (ref.context.mounted && ref.read(masterVolumeLockProvider) == locked) {
      ref.read(masterVolumeLockProvider.notifier).state = null;
      ref.read(presetLoadStatusProvider.notifier).state =
          'Master lock released: $e';
    }
    return actual;
  }
}

/// When the user last edited a global control (Master / levels). The background
/// poll skips for a moment after so it can't clobber an in-progress knob drag.
final _globalEditAtProvider = StateProvider<DateTime?>((_) => null);

/// Re-applies the fields the reg-0x10 dump doesn't carry — Power Confirm, Batt
/// Only and the EXP/FS targets live in their own registers — so a re-read/poll
/// doesn't reset them after the user sets them (writes are bound; their read
/// isn't yet).
GlobalSettings _withUnreadable(GlobalSettings decoded, GlobalSettings? prev) =>
    prev == null
    ? decoded
    : decoded.copyWith(
        powerConfirm: prev.powerConfirm,
        battOnly: prev.battOnly,
        expFsTarget: prev.expFsTarget,
        expFsTarget2: prev.expFsTarget2,
      );

/// Actively query the firmware independently of the stock global dump.
Future<String?> refreshCfwVersion(WidgetRef ref) async {
  if (!ref.read(connectionStateProvider)) return null;
  final device = ref.read(deviceServiceProvider);
  final epoch = device.connectionEpoch;
  final version = await device.requestCfwVersion();
  if (!ref.context.mounted ||
      !ref.read(connectionStateProvider) ||
      ref.read(deviceServiceProvider) != device ||
      device.connectionEpoch != epoch) {
    return null;
  }
  if (version != null) {
    ref.read(detectedCfwVersionProvider.notifier).state = version;
    ref.read(firmwareProfileProvider.notifier).state =
        FirmwareProfile.pocketMasterCfw;
  }
  return version;
}

/// Reads + decodes the device-global settings into [globalSettingsProvider] and
/// syncs [globalVolumeProvider] so the master slider reflects the real value.
/// Best-effort; leaves providers unchanged on a missing/malformed dump. Holds
/// [presetLoadingProvider] for the duration so the level sliders are disabled
/// (a mid-read edit can't be clobbered by the read's result) and a preset load
/// can't run a state-dump request against the same inbound stream concurrently.
Future<void> refreshGlobalSettings(WidgetRef ref) async {
  if (ref.read(presetLoadingProvider)) return; // don't read mid-load

  final service = ref.read(deviceServiceProvider);

  ref.read(presetLoadingProvider.notifier).state = true;

  try {
    final dump = await service.requestGlobalSettings();

    if (dump == null) return;

    final cfwVersion = cfwVersionMarker(dump);
    if (cfwVersion != null && ref.read(detectedCfwVersionProvider) == null) {
      ref.read(detectedCfwVersionProvider.notifier).state = cfwVersion;
      ref.read(firmwareProfileProvider.notifier).state =
          FirmwareProfile.pocketMasterCfw;
    }

    final g = const GlobalSettingsDecoder().decode(dump);

    if (g == null) return;

    final checked = await _enforceMasterLock(ref, g);
    final merged = _withUnreadable(checked, ref.read(globalSettingsProvider));

    ref.read(globalSettingsProvider.notifier).state = merged;
    ref.read(globalVolumeProvider.notifier).state = merged.globalVolume;
  } catch (_) {
    // best-effort
  } finally {
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

/// Guards [pollGlobalSettings] against self-overlap: a stalled poll must not let
/// the next 2s tick stack another request on the serialized IO gate.
bool _pollInFlight = false;

/// Background poll that keeps the Master knob (and dialog levels) in sync with
/// on-pedal changes — the pedal never pushes global-settings edits. Unlike
/// [refreshGlobalSettings] this does NOT hold [presetLoadingProvider] (so it
/// never disables knobs or blocks edits) and it skips while the user is editing
/// a global control, so it can't clobber an in-progress knob drag. Best-effort;
/// silent on any timeout/decode failure.
Future<void> pollGlobalSettings(WidgetRef ref) async {
  bool isEditingRecently() {
    final t = ref.read(_globalEditAtProvider);

    return t != null &&
        DateTime.now().difference(t) < const Duration(milliseconds: 1500);
  }

  if (_pollInFlight || ref.read(presetLoadingProvider) || isEditingRecently()) {
    return;
  }

  _pollInFlight = true;

  try {
    String? dump;

    try {
      dump = await ref.read(deviceServiceProvider).requestGlobalSettings();
    } catch (_) {
      return;
    }

    if (dump == null) return;

    final g = const GlobalSettingsDecoder().decode(dump);

    if (g == null) return;

    // Re-check after the async gap — a drag or load may have started meanwhile.
    if (ref.read(presetLoadingProvider) || isEditingRecently()) return;

    final checked = await _enforceMasterLock(ref, g);
    final merged = _withUnreadable(checked, ref.read(globalSettingsProvider));

    ref.read(globalSettingsProvider.notifier).state = merged;
    ref.read(globalVolumeProvider.notifier).state = merged.globalVolume;
  } finally {
    _pollInFlight = false;
  }
}

/// Sets a device-global dB level ([name] is a `globalCommands` key such as
/// 'inputLevel'/'fxRecLevel'/'btRecLevel'/'monitorLevel'), optimistically
/// updating [globalSettingsProvider]. Not a preset edit. No-op mid-load.
Future<void> setGlobalLevel(WidgetRef ref, String name, int value) async {
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  ref.read(_globalEditAtProvider.notifier).state = DateTime.now();
  final data = ref.read(dataAssetsProvider).valueOrNull;

  if (data == null) return;

  final frame = data.commands.globalCommand(name, value);

  if (frame == null) return;

  // Capture notifiers + the current value BEFORE the await: this runs from the
  // settings dialog, whose WidgetRef is disposed if the dialog closes mid-send,
  // so no `ref` may be touched after the await.
  final settings = ref.read(globalSettingsProvider.notifier);
  final status = ref.read(presetLoadStatusProvider.notifier);
  final current = ref.read(globalSettingsProvider);

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
  } catch (e) {
    status.state = 'edit failed: $e';

    return;
  }

  if (current != null) {
    settings.state = switch (name) {
      'inputLevel' => current.copyWith(inputLevel: value),
      'fxRecLevel' => current.copyWith(fxRecLevel: value),
      'btRecLevel' => current.copyWith(btRecLevel: value),
      'monitorLevel' => current.copyWith(monitorLevel: value),
      _ => current,
    };
  }
}

/// Address `(a0,a1)` of each device-global setting written via a synthesized
/// dumpRecord frame (bound from the 2026-07-24 labeled capture). Levels + master
/// volume keep their own captured-frame path ([setGlobalLevel]/[setGlobalVolume]).
const _globalSettingAddress = <String, (int, int)>{
  'mode': (0x04, 0x04),
  'reamp': (0x06, 0x04),
  'expFsType': (0x01, 0x05),
  'backlight': (0x03, 0x02),
  'eco': (0x04, 0x02),
  'powerConfirm': (0x05, 0x02),
  'battOnly': (0x06, 0x02),
};

/// Writes a device-global setting by synthesizing its frame ([name] is a key of
/// [_globalSettingAddress]), optimistically updating [globalSettingsProvider].
/// Not a preset edit. No-op mid-load. Mirrors [setGlobalLevel].
Future<void> setGlobalSetting(WidgetRef ref, String name, int value) async {
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  final addr = _globalSettingAddress[name];

  if (addr == null) return;

  ref.read(_globalEditAtProvider.notifier).state = DateTime.now();

  final frame = GlobalSettingWriter.dumpRecord(
    a0: addr.$1,
    a1: addr.$2,
    value: value,
  );

  // Capture notifiers + current value BEFORE the await: this runs from the
  // settings dialog, whose WidgetRef is disposed if it closes mid-send.
  final settings = ref.read(globalSettingsProvider.notifier);
  final status = ref.read(presetLoadStatusProvider.notifier);
  final current = ref.read(globalSettingsProvider);

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
  } catch (e) {
    status.state = 'edit failed: $e';

    return;
  }

  if (current != null) {
    settings.state = switch (name) {
      'mode' => current.copyWith(mode: value),
      'reamp' => current.copyWith(reamp: value),
      'expFsType' => current.copyWith(expFsType: value),
      'backlight' => current.copyWith(backlight: value),
      'eco' => current.copyWith(eco: value),
      'powerConfirm' => current.copyWith(powerConfirm: value),
      'battOnly' => current.copyWith(battOnly: value),
      _ => current,
    };
  }
}

/// Writes an EXP/FS Target; the current [GlobalSettings.expFsType] picks the
/// register/sub: EXP → reg 0x17 sub 01; SingleFS → reg 0x16 sub 00; DualFS →
/// reg 0x16 sub 02 (Func 1) or 04 (Func 2, [isFunc2]). Optimistic; no-op
/// mid-load. Not in the settings dump, so it's a write-only (optimistic) value.
Future<void> setExpFsTarget(
  WidgetRef ref,
  int value, {
  bool isFunc2 = false,
}) async {
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  final settings = ref.read(globalSettingsProvider.notifier);
  final status = ref.read(presetLoadStatusProvider.notifier);
  final current = ref.read(globalSettingsProvider);
  final type = current?.expFsType ?? 0;

  final (reg, sub) = switch (type) {
    0 => (0x17, 0x01), // EXP
    1 => (0x16, 0x00), // SingleFS
    _ => isFunc2 ? (0x16, 0x04) : (0x16, 0x02), // DualFS Func 1 / Func 2
  };

  ref.read(_globalEditAtProvider.notifier).state = DateTime.now();

  final frame = GlobalSettingWriter.registerWrite(
    reg: reg,
    sub: sub,
    value: value,
  );

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
  } catch (e) {
    status.state = 'edit failed: $e';

    return;
  }

  if (current != null) {
    settings.state = isFunc2
        ? current.copyWith(expFsTarget2: value)
        : current.copyWith(expFsTarget: value);
  }
}

/// Sends the Factory Reset command (write op `0x11`, selector `0x3F`, no payload,
/// verified byte-exact against the captured frame). The pedal ACKs, then reboots
/// and drops the link — the existing connection-drop handling takes over.
/// Fire-and-forget; the caller gates it behind a confirmation.
Future<void> factoryReset(WidgetRef ref) async {
  final frame = GlobalSettingWriter.action(selector: 0x3F);
  final status = ref.read(presetLoadStatusProvider.notifier);

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
    status.state = 'factory reset — pedal rebooting';
  } catch (e) {
    status.state = 'reset failed: $e';
  }
}

/// Switches the amp slot between Factory amp-models and Clone/User-Profile mode
/// (sends `ampClone`/`ampFactory`), marks the preset modified, then re-reads
/// state. The raw dump only flips the `isCloneMode` bit, but `PresetStateDecoder`
/// *derives* module state from it (it forces IR on in clone mode), so a re-read
/// is needed for the decoded state to be correct. `isCloneMode` is flipped
/// optimistically first so the toggle responds immediately. No-op mid-load.
Future<void> setAmpMode(WidgetRef ref, bool isClone) async {
  if (!_canEditLivePreset(ref)) return;
  if (ref.read(presetLoadingProvider)) return; // don't edit mid-load

  final data = ref.read(dataAssetsProvider).valueOrNull;

  if (data == null) return;

  final frame = isClone ? data.commands.ampClone : data.commands.ampFactory;

  try {
    await ref.read(deviceServiceProvider).sendFrame(frame);
  } catch (e) {
    ref.read(presetLoadStatusProvider.notifier).state = 'edit failed: $e';

    return;
  }

  final st = ref.read(currentPresetStateProvider);

  if (st != null) {
    ref.read(currentPresetStateProvider.notifier).state = st.copyWith(
      isCloneMode: isClone,
      // The decoder forces IR on in clone mode; mirror that optimistically so
      // the IR chip doesn't briefly contradict the toggle before the refresh.
      // (Factory direction: IR reverts to its raw bit, only knowable from the
      // refresh, so leave moduleStates for refreshDecodedState to correct.)
      moduleStates: isClone
          ? {...st.moduleStates, 'IR': true}
          : st.moduleStates,
    );
  }

  ref.read(presetModifiedProvider.notifier).state = true;
  await Future<void>.delayed(const Duration(milliseconds: 400));
  await refreshDecodedState(ref);
  // The AMP slot's editor target changes with the mode (module 3 factory <-> 9
  // clone). Point the editor at the new slot so the AMP editor (which now hosts
  // the Clone Mode toggle) stays open on the amp. Set AFTER the refresh so the
  // editor keeps showing the old amp during the round-trip rather than flashing
  // "no decoded effect"; this update lands in the same rebuild as the decode.
  ref.read(selectedModuleProvider.notifier).state = isClone ? 9 : 3;
}
