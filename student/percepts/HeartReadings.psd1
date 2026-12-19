@{
    Schema = 1
    Name = 'Heart pronunciation candidate'
    Language = 'en-US'
    Qualification = 'Candidate'
    Path = 'pronunciation/readings.tsv'
    SHA256 = '33BAD25F85F38929BF10B4D0812BD18ABA7F21A51A786222E8EECA2E426FD4AC'
    # Margin under which a word keeps the shipping pronunciation, as the labelled sentences set it.
    Least = 0.7
    Sources = @(
        @{ Name = 'Moby Pronunciator'; Use = 'Role and capitalised rows that the phonemizer merges or drops'; License = 'Public domain' }
        @{ Name = 'Open English WordNet 2025'; Use = 'Pronunciations by part of speech, senses and definitions'; License = 'CC BY 4.0. Derived from Princeton WordNet (WordNet License). Credit both Princeton WordNet and the Open English WordNet team' }
        @{ Name = 'Wikipedia Homograph Data, training split'; Use = 'Which reading a word has in 14,487 sentences'; License = 'Apache 2.0' }
        @{ Name = 'Project Gutenberg, 40 books'; Use = 'Where words that are always or never verbs stand in dialogue'; License = 'Public domain in the United States' }
    )
}
