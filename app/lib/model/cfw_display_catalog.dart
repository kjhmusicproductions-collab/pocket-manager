import 'data_assets.dart';
import 'effect_definition.dart';
import 'effect_library.dart';
import 'effect_signatures.dart';

/// Display identifiers observed in the public CFW editor's data tables,
/// checked 2026-12-04. These add labels only, with no parameter schema or
/// selection/write commands. Keep stock data isolated from this extension.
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

DataAssets withCfwDisplayCatalog(DataAssets stock) {
  final effects = EffectLibrary({
    ...stock.effects.effects,
    for (final entry in cfwDisplayNames.entries)
      entry.key: EffectDefinition(
        id: entry.key,
        name: entry.value,
        descriptionEn: 'CFW model · read-only identification',
        params: const [],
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
