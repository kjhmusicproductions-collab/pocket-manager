import 'cfw_studio_models.dart';
import 'data_assets.dart';
import 'effect_definition.dart';
import 'effect_library.dart';
import 'effect_signatures.dart';

/// Display identifiers observed in the public CFW editor's data tables,
/// checked against the CFW 1.1.5 public effect library. Live command
/// mappings are defined separately.
const cfwDisplayNames = <int, String>{
  717: 'Float',
  718: 'Shake',
  427: 'Mark 2x10',
  428: 'Ampg 4x10',
  422: 'User IR 6',
  423: 'User IR 7',
  424: 'User IR 8',
  425: 'User IR 9',
  426: 'User IR 10',
  906: 'User Profile 6',
  907: 'User Profile 7',
  908: 'User Profile 8',
  909: 'User Profile 9',
  910: 'User Profile 10',
};

/// Models already in the shared Smart Box library that the CFW manual
/// documents on Pocket Master 1.1.5 with the same model IDs and commands.
const cfw115SmartBoxEffects = <int, Set<int>>{
  1: {119, 120, 121, 122, 123, 124, 125, 126, 127, 601, 602, 603},
  3: {
    323,
    324,
    325,
    326,
    327,
    328,
    329,
    330,
    331,
    332,
    333,
    334,
    335,
    336,
    337,
    338,
  },
  4: {421},
  6: {119, 120, 121, 122, 123, 124, 125, 126, 127, 601, 602, 603},
  7: {710, 711, 712, 713, 714, 715, 716, 717, 718},
};

/// Menu markers for known custom slots and CFW models. Built-in stock
/// models keep their existing names and appearance.
String? effectSourceMarker(int effectId, {bool availableOnCfw = false}) =>
    switch (effectId) {
      >= 416 && <= 420 => 'User IR',
      >= 422 && <= 426 => 'User IR · CFW',
      >= 901 && <= 905 => 'User Clone',
      >= 906 && <= 910 => 'User Clone · CFW',
      _
          when availableOnCfw ||
              cfwDisplayNames.containsKey(effectId) ||
              cfwStudioModels.containsKey(effectId) =>
        'CFW',
      _ => null,
    };

DataAssets withCfwDisplayCatalog(DataAssets stock) {
  final effects = EffectLibrary({
    ...stock.effects.effects,
    for (final model in cfwStudioModels.values)
      model.definition.id: model.definition,
    for (final entry in cfwDisplayNames.entries)
      entry.key: EffectDefinition(
        id: entry.key,
        name: entry.value,
        descriptionEn: '',
        // The CFW effect table defines identical control encodings for
        // these models and their corresponding stock schema.
        params:
            stock.effects.byId(switch (entry.key) {
              717 || 718 => 701,
              >= 906 && <= 910 => 901,
              _ => 401,
            })?.params ??
            const [],
      ),
  });
  const extraSignatures = <int, Map<String, int>>{
    4: {
      '070005000001': 422,
      '070006000001': 423,
      '070007000001': 424,
      '070008000001': 425,
      '070009000001': 426,
      '070306000000': 427,
      '070308000000': 428,
    },
    7: {'0101': 717, '0305': 718},
    9: {'05': 906, '06': 907, '07': 908, '08': 909, '09': 910},
  };
  return DataAssets(
    effects: effects,
    signatures: EffectSignatures({
      for (final entry in stock.signatures.byModule.entries)
        entry.key: ModuleSignatures(entry.value.offset, entry.value.length, {
          ...entry.value.signatureToFxId,
          ...?extraSignatures[entry.key],
        }),
    }),
    commands: stock.commands,
    modules: stock.modules,
    characters: stock.characters,
    parameters: stock.parameters,
    capabilities: stock.capabilities,
  );
}
