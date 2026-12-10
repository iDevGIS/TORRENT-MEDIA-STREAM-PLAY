// Three words the phone and the PC both show while a phone pairs through the relay ("river · lamp · seven"), so
// the PC's owner can check with the friend that the phone asking is theirs. They come from k (in the QR / link, never
// on the wire) and both nonces. The PC's side: app/p2pstream/deck/words.py, the same list (change both together).
import 'package:crypto/crypto.dart' as c;

import 'tmsp_crypto.dart';

const List<String> kCheckWords = [
  'acid', 'acorn', 'actor', 'alarm', 'album', 'alley', 'amber', 'anchor', 'angel', 'apple', 'apron', 'arrow',
  'atlas', 'attic', 'aunt', 'autumn', 'badge', 'bagel', 'baker', 'bamboo', 'banjo', 'barn', 'basil', 'basket',
  'beach', 'beacon', 'bean', 'bear', 'beetle', 'bell', 'bench', 'berry', 'bison', 'blade', 'blanket', 'bloom',
  'boat', 'bonnet', 'bottle', 'bowl', 'brick', 'bridge', 'brook', 'brush', 'bubble', 'bucket', 'bugle', 'cabin',
  'cactus', 'camel', 'candle', 'canoe', 'canvas', 'canyon', 'cargo', 'carrot', 'castle', 'cedar', 'cello', 'chalk',
  'cherry', 'chess', 'cider', 'cliff', 'clock', 'cloud', 'clover', 'cobra', 'comet', 'copper', 'coral', 'cotton',
  'cougar', 'crane', 'crayon', 'cricket', 'crown', 'cube', 'daisy', 'delta', 'denim', 'desert', 'diamond', 'dingo',
  'dolphin', 'donkey', 'dragon', 'drum', 'eagle', 'easel', 'echo', 'elbow', 'elk', 'ember', 'emerald', 'engine',
  'fable', 'falcon', 'feather', 'fern', 'ferry', 'fiddle', 'field', 'flame', 'flute', 'forest', 'fossil', 'fox',
  'frost', 'garden', 'garlic', 'gecko', 'geyser', 'ginger', 'glacier', 'globe', 'goose', 'grape', 'gravel', 'guitar',
  'hammock', 'harbor', 'harp', 'hazel', 'heron', 'hill', 'honey', 'hopper', 'igloo', 'iris', 'island', 'ivory',
  'jacket', 'jaguar', 'jasmine', 'jelly', 'jewel', 'jungle', 'kayak', 'kettle', 'kiwi', 'koala', 'ladder', 'lagoon',
  'lamp', 'lantern', 'lemon', 'lily', 'lime', 'lizard', 'llama', 'lotus', 'magnet', 'mango', 'maple', 'marble',
  'meadow', 'melon', 'meteor', 'mint', 'mirror', 'mitten', 'moon', 'moose', 'mosaic', 'moth', 'mountain', 'mule',
  'nectar', 'needle', 'nest', 'noodle', 'nutmeg', 'oak', 'oasis', 'ocean', 'olive', 'onion', 'orbit', 'orchid',
  'otter', 'owl', 'paddle', 'panda', 'paper', 'parrot', 'peach', 'pearl', 'pebble', 'pepper', 'piano', 'pickle',
  'pigeon', 'pillow', 'pine', 'planet', 'plum', 'pony', 'poppy', 'prism', 'pumpkin', 'quail', 'quartz', 'quill',
  'rabbit', 'radio', 'rain', 'raven', 'reef', 'ribbon', 'river', 'robin', 'rocket', 'rose', 'ruby', 'saddle',
  'salmon', 'sand', 'satin', 'scarf', 'seal', 'shell', 'sierra', 'silk', 'silver', 'sky', 'sloth', 'snail', 'spark',
  'sparrow', 'spider', 'spoon', 'spruce', 'squid', 'star', 'stone', 'storm', 'sugar', 'summit', 'swan', 'tiger',
  'timber', 'tomato', 'topaz', 'torch', 'tulip', 'tundra', 'turtle', 'umbrella', 'valley', 'velvet', 'violet',
  'walnut', 'whale', 'willow', 'zebra',
];

/// words = the first 3 bytes of HMAC(k, "words" || nonce || cnonce), one word each.
List<String> checkWords(List<int> k, String nonce, String cnonce) {
  final h = c.Hmac(c.sha256, k).convert([...'words'.codeUnits, ...b64urlDecode(nonce), ...b64urlDecode(cnonce)]).bytes;
  return [for (final b in h.take(3)) kCheckWords[b]];
}
