@{
    Schema = 1
    Name = 'Heart pronunciation candidate'
    Language = 'en-US'
    Qualification = 'Candidate'
    Path = 'pronunciation/readings.tsv'
    SHA256 = '37CA7D3E78D0925D2E48D96D54E9069784B628946FDCA6BCAF7BBCAAE679B84E'
    # Margin under which a word keeps the shipping pronunciation, as the labelled sentences set it.
    Least = 0.7
    Sources = @(
        @{ Name = 'Moby Pronunciator'; Use = 'Role and capitalised rows that the phonemizer merges or drops'; License = 'Public domain' }
        @{ Name = 'Open English WordNet 2025'; Use = 'Pronunciations by part of speech, senses and definitions'; License = 'CC BY 4.0. Derived from Princeton WordNet (WordNet License). Credit both Princeton WordNet and the Open English WordNet team' }
        @{ Name = 'Wikipedia Homograph Data, training split'; Use = 'Which reading a word has in 14,487 sentences'; License = 'Apache 2.0' }
        @{ Name = 'Misaki us_gold dictionary'; Use = 'Corrected pronunciations of ordinary words, only where a second dictionary agrees'; License = 'Apache 2.0' }
        @{ Name = 'Oxford Basic American Dictionary, 2011'; Use = 'Confirms those corrections. No text or pronunciation of it is included'; License = 'Copyrighted, consulted only' }
        @{ Name = 'Project Gutenberg, 40 books'; Use = 'Where words that are always or never verbs stand in dialogue'; License = 'Public domain in the United States' }
    )
}
