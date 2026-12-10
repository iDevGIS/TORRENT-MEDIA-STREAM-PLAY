"""Three words the PC and a phone pairing over the relay both show ("river · lamp · seven"), so the PC's owner can
check with the friend that the phone asking is theirs. The words come from k (in the QR / link, never on the wire)
and both nonces: the relay can't make a pair of ends that agree. mobile/lib/core/words.dart has the same list."""
from __future__ import annotations

import hashlib
import hmac

from . import crypto

WORDS = """acid acorn actor alarm album alley amber anchor angel apple apron arrow atlas attic aunt autumn
badge bagel baker bamboo banjo barn basil basket beach beacon bean bear beetle bell bench berry
bison blade blanket bloom boat bonnet bottle bowl brick bridge brook brush bubble bucket bugle cabin
cactus camel candle canoe canvas canyon cargo carrot castle cedar cello chalk cherry chess cider cliff
clock cloud clover cobra comet copper coral cotton cougar crane crayon cricket crown cube daisy delta
denim desert diamond dingo dolphin donkey dragon drum eagle easel echo elbow elk ember emerald engine
fable falcon feather fern ferry fiddle field flame flute forest fossil fox frost garden garlic gecko
geyser ginger glacier globe goose grape gravel guitar hammock harbor harp hazel heron hill honey
hopper igloo iris island ivory jacket jaguar jasmine jelly jewel jungle kayak kettle kiwi koala ladder
lagoon lamp lantern lemon lily lime lizard llama lotus magnet mango maple marble meadow melon meteor
mint mirror mitten moon moose mosaic moth mountain mule nectar needle nest noodle nutmeg oak oasis
ocean olive onion orbit orchid otter owl paddle panda paper parrot peach pearl pebble pepper piano
pickle pigeon pillow pine planet plum pony poppy prism pumpkin quail quartz quill rabbit radio rain
raven reef ribbon river robin rocket rose ruby saddle salmon sand satin scarf seal shell sierra silk
silver sky sloth snail spark sparrow spider spoon spruce squid star stone storm sugar summit swan
tiger timber tomato topaz torch tulip tundra turtle umbrella valley velvet violet walnut whale willow zebra""".split()
assert len(WORDS) == 256 and len(set(WORDS)) == 256


def check_words(k: bytes, nonce: str, cnonce: str) -> list[str]:
    """words = the first 3 bytes of HMAC(k, "words" || nonce || cnonce), one word each."""
    h = hmac.new(k, b"words" + crypto.b64d(nonce) + crypto.b64d(cnonce), hashlib.sha256).digest()
    return [WORDS[b] for b in h[:3]]
