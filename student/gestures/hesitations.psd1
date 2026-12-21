# Hesitations heard in one clip on 2026-12-21 and kept on purpose. They began as a mistake: the rest between two speakers was
# put on the last space before a word, where the voice is already on its way into that word, so it held the start of the word
# instead of being quiet. The text has no stutter, dash or trailing off in it. Kokoroku.ps1 at the commit below makes the same
# sound to the last bit. Phones and Ticks make it again after the front end changes.
@{
    Schema = 1
    Commit = '256fd82'
    Composition = 'Preferred'
    Voice = 'Heart'
    Text = 'Kathryn asked Tuvok, Neelix and B''Elanna Torres to meet her on the holodeck at five o''clock. B''Elanna''s toys were in the airlock. “No! Get out!” “I''m ready,” said Lt. Paris. “Is the treasure safe?” “Come closer, and I''ll tell you.”'
    Audio = '2F346175A2ABFD14BD8CEF0654600095E1E0327C2F9A950C452D712E246F09A0'   # SHA-256 of the 32-bit samples
    Clip = 'hesitations.wav'   # the same sound in 16 bits
    Phones = 'kˈæθɹɪn ˈæskt tˈuvˌɑk , nˈilɪks æn bɛlˈænə tˈɔɹəs tʊ mˈit hɜɹ ˈɑn ðə hˈOlədˌɛk æt fˌIv əklˈɑk . bɛlˈænəz tˈYz wɜɹ ɪn ðɪ ˈɛɹlˌɑk . " nˈO ! ɡˈɛt ˈWt ! " " Im ɹˈɛdi , " sˈɛd lutˈɛnənt pˈæɹɪs . " ɪz ðə tɹˈɛʒəɹ sˈAf ? " " kˈʌm klˈOsəɹ , æn Il tˈɛl ju . "'
    # 25 ms each: the opening edge, one for each phone, and the closing edge
    Ticks = 14, 2, 3, 1, 3, 2, 2, 2, 3, 3, 3, 2, 1, 1, 3, 2, 3, 4, 3, 4, 5, 10, 4, 2, 2, 1, 2, 3, 3, 3, 2, 4, 2, 1, 2, 2, 2, 3, 2, 4, 2, 2, 4, 3, 2, 3, 2, 3, 3, 2, 2, 1, 2, 2, 1, 2, 3, 1, 2, 1, 2, 2, 3, 3, 2, 1, 1, 1, 1, 3, 1, 2, 3, 2, 2, 2, 2, 2, 2, 2, 1, 2, 2, 1, 3, 3, 1, 1, 2, 3, 3, 5, 5, 16, 4, 1, 13, 2, 3, 2, 4, 2, 2, 2, 1, 2, 2, 4, 4, 1, 2, 1, 2, 2, 2, 1, 1, 1, 1, 2, 3, 3, 2, 3, 3, 2, 4, 15, 3, 1, 1, 1, 20, 2, 4, 4, 3, 1, 14, 1, 2, 2, 1, 2, 3, 4, 7, 1, 1, 1, 1, 1, 1, 20, 2, 2, 2, 2, 3, 3, 5, 10, 3, 1, 2, 1, 3, 2, 3, 3, 1, 2, 1, 3, 2, 2, 1, 1, 2, 1, 2, 2, 2, 2, 2, 3, 4, 17, 2, 1, 1, 1, 21, 2, 1, 1, 1, 1, 2, 2, 1, 2, 2, 2, 2, 2, 3, 2, 4, 3, 11, 2, 2, 1, 1, 1, 1, 18, 2, 2, 2, 2, 2, 2, 1, 3, 3, 2, 3, 4, 2, 1, 2, 2, 2, 2, 2, 3, 2, 2, 2, 2, 2, 2, 3, 10, 6, 1, 1, 1, 1
    # Learned is what the timing table gave before the rests were added. At counts phones from 0 and is the space before the word. Energy and Pitch are what the voice did there, 80 a second.
    # The hesitation is the one to copy: it was picked by ear.
    Heard = @(
        @{ Kind = 'Stammer'; Word = 'No'; Heard = 'n-n-n-no'; At = 131; Seconds = 8.875; Learned = 2; Ticks = 20
            Energy = 1.4, 2.4, 3.2, 3.5, 3.4, 3.5, 3.7, 3.8, 3.8, 3.8, 4, 4.1, 3.9, 4, 4.1, 4.2, 4.1, 4.1, 4.1, 4.2, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8, 4.9, 5.1, 5.2, 5.4, 5.6, 5.9, 6.1, 6.4, 6.7, 7.1, 7.7, 8, 8.4
            Pitch = 85, 91, 96, 101, 105, 108, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 120, 121, 122, 124, 125, 126, 127, 128, 130, 132, 135, 138, 141, 145, 149, 154, 159, 166, 173, 180, 187, 193, 196 }
        @{ Kind = 'Drawn'; Word = 'I''m'; Heard = 'ahhh-I''m'; At = 152; Seconds = 10.775; Learned = 3; Ticks = 20
            Energy = 2.4, 3.4, 3.9, 4.2, 4.2, 4.3, 4.9, 5, 4.5, 4.5, 4.7, 4.7, 4.6, 4.6, 4.7, 4.8, 4.7, 4.7, 4.7, 4.7, 4.7, 4.8, 4.8, 4.9, 4.9, 5, 5.1, 5.2, 5.3, 5.4, 5.5, 5.7, 5.9, 6.1, 6.3, 6.6, 7.4, 7.9, 8.3, 8.7
            Pitch = 118, 130, 142, 152, 160, 165, 169, 170, 170, 169, 167, 166, 165, 165, 166, 166, 167, 167, 168, 168, 169, 170, 170, 171, 172, 173, 174, 176, 178, 181, 184, 187, 192, 197, 203, 210, 216, 222, 224, 224 }
        @{ Kind = 'Hesitation'; Word = 'Is'; Heard = 'i-i-is, playing coy'; At = 191; Seconds = 13.825; Learned = 2; Ticks = 21
            Energy = 0, 1, 1.9, 2.2, 2, 2.2, 2.3, 2.4, 2.4, 2.5, 2.7, 2.8, 2.7, 2.8, 2.9, 3, 2.9, 3, 3, 3.1, 3.1, 3.2, 3.2, 3.3, 3.3, 3.4, 3.6, 3.7, 3.7, 3.9, 4, 4.2, 4.1, 4.3, 4.5, 4.7, 4.9, 5.2, 6.1, 6.6, 6.6, 6.7
            Pitch = 74, 78, 82, 86, 89, 91, 93, 95, 96, 97, 99, 100, 101, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 118, 120, 123, 126, 130, 134, 140, 146, 154, 162, 170, 177, 182 }
        @{ Kind = 'Unnamed'; Word = 'B''Elanna'; Heard = ''; At = 95; Seconds = 6.375; Learned = 3; Ticks = 13
            Energy = -4.1, -1.5, -0.5, -0, 0.1, 0.4, 1.1, 1.3, 1.2, 1.4, 1.8, 2, 2.2, 2.4, 2.7, 3, 3.1, 3.4, 3.9, 4.2, 4.6, 5, 5, 5.6, 7, 8.2
            Pitch = 11, 68, 71, 76, 81, 87, 92, 97, 100, 103, 105, 108, 111, 115, 119, 123, 126, 130, 135, 140, 146, 153, 160, 167, 172, 174 }
        @{ Kind = 'Unnamed'; Word = 'Get'; Heard = ''; At = 137; Seconds = 9.725; Learned = 2; Ticks = 14
            Energy = -4.4, -2, -1.1, -0.7, -0.1, 0.2, 0.5, 0.8, 0.8, 1, 1.2, 1.4, 1.6, 1.8, 2.5, 2.7, 2.5, 2.8, 2.9, 3.2, 3.8, 4.1, 4.2, 4.6, 4.9, 5.5, 6.5, 7.2
            Pitch = 71, 73, 77, 82, 87, 91, 94, 97, 100, 103, 106, 110, 114, 118, 122, 125, 127, 128, 129, 131, 134, 138, 144, 152, 160, 169, 178, 184 }
        @{ Kind = 'Unnamed'; Word = 'Come'; Heard = ''; At = 216; Seconds = 15.65; Learned = 3; Ticks = 18
            Energy = -0.5, 0.4, 0.9, 1.2, 1.3, 1.4, 1.6, 1.7, 1.4, 1.5, 1.6, 1.7, 1.5, 1.6, 1.7, 1.8, 1.6, 1.7, 1.7, 1.8, 2, 2.1, 2.1, 2.2, 2.3, 2.5, 2.6, 2.7, 2.8, 3, 3.2, 3.6, 4.1, 4.6, 4.9, 5.1
            Pitch = 67, 70, 73, 77, 80, 83, 85, 86, 86, 85, 85, 85, 86, 87, 87, 88, 89, 90, 92, 93, 94, 96, 98, 101, 104, 108, 112, 115, 120, 124, 130, 137, 146, 157, 169, 180 }
    )
}
