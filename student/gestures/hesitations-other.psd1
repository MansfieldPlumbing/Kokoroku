# The held starts on words other than the ones they were found on. Heard on 2026-12-21 and kept as a reference; which of the four
# words sounded right was not said yet, so none is marked as judged. Commit is the one this sound was made again from. $voice.Hesitate(Text, Hold) makes it again.
@{
    Schema = 1
    Commit = '98aaaf4'
    Composition = 'Preferred'
    Voice = 'Heart'
    Text = 'I think we should leave now, but maybe you can stay. Nobody knows.'
    Audio = '5BC1A08E763753C95EBC4505851DBAED93C42E5E61B6FD8C4F106DDBD74A068C'   # SHA-256 of the 32-bit samples
    Clip = 'hesitations-other.wav'   # the same sound in 16 bits
    Phones = 'I θˈɪŋk wi ʃʊd lˈiv nˈW , bʌt mˈAbi ju kæn stˈA . nˈObədi nˈOz .'
    # 25 ms each: the opening edge, one for each phone, and the closing edge
    Ticks = 13, 2, 2, 1, 1, 1, 2, 2, 20, 2, 2, 2, 2, 2, 1, 2, 1, 3, 2, 1, 2, 2, 5, 5, 2, 1, 2, 2, 1, 1, 20, 1, 2, 3, 2, 2, 2, 1, 1, 2, 2, 2, 2, 19, 2, 3, 5, 10, 4, 11, 13, 1, 3, 3, 2, 2, 2, 2, 2, 2, 5, 5, 12, 5, 2, 1
    # At is the space that was held, counted in phones from 0. Added is the time it was given.
    Hold = @(
        @{ Kind = 'Hesitation'; Word = 'we'; Amount = 1; At = 7; Added = 19 }
        @{ Kind = 'Stammer'; Word = 'maybe'; Amount = 1; At = 29; Added = 18 }
        @{ Kind = 'Drawn'; Word = 'stay'; Amount = 1; At = 42; Added = 17 }
        @{ Kind = 'Hesitation'; Word = 'Nobody'; Amount = 0.5; At = 49; Added = 10 }
    )
}
