@{
    Schema = 1
    Name = 'Heart timing candidate'
    Voice = 'af_heart'
    Qualification = 'Candidate'
    Format = 'StudentTiming/1'
    Precision = 'Float32'
    DurationHz = 40
    SilenceHz = 80
    Tables = @(
        @{
            Name = 'TimingContext'
            Path = 'timing/context.bin'
            Numbers = 5836
            Limit = 8
            SHA256 = '6BE2DA9FAE40C7BCC7FD949AD0008BD45B017B4F8A6CB99B635194F1E84D50DB'
            # The 620 strings below, and 109 more: the 73 sentences and 48 openings that showed the faults of the other two.
            EvidenceSHA256 = '1C497E49E6530EDFD90FEBDEC46E5419B576A187867CD83234D5A9915910E392'
        }
        @{
            Name = 'TimingComposition'
            Path = 'timing/composition.bin'
            Numbers = 5668
            Limit = 8
            SHA256 = '02CC43A6356053D9641065119803ED260943E473160C451BE1AF7ED552023D04'
        }
        @{
            Name = 'TimingCompact'
            Path = 'timing/compact.bin'
            Numbers = 758
            Limit = 128
            SHA256 = 'F44812257777ACFFDC0FA690F2F3EAC9C679697E0A921987E1072B47CD4477EA'
        }
    )
    Acquisition = @{
        Repository = 'ProceduralLearning'
        Revision = '97e2fc1'
        Entry = 'student/Invoke-StudentTimingInquiry.ps1'
        Result = 'docs/results/timing-relationships-20261218.md'
        # Stock Heart durations and N for 620 distinct phone strings, 150,915 symbols with their edges.
        Evidence = 'controls.bin'
        EvidenceSHA256 = 'F3E2A33FF4FC241983F4E98370B4AA3E5A7563102100FAC0BB9CBA00B47454B4'
        Operation = '8f3b6c1e-41d7-4b0a-9c55-7d20c5e1a101'
        OperationRevision = '4c9e2b70-6a1d-4f7e-8b1b-9e0a6d2f0003'
    }
    Applicability = @{
        Voice = 'af_heart only. The relationships were not tested on another voice.'
        Speed = 1
        MostSymbols = 510
        Phones = 'The output of the pinned Phonemizer.dll'
        NoTiming = 'A symbol outside the table alphabet is refused. The ellipsis character is outside it.'
        Quotes = 'Curly quotes are read as straight ones. In 12 twin sentences stock Heart gave 96.2% of 530 symbols the same duration.'
        NoPitch = 'Pitch, N and field still use the shipping tables and keep their floor of 3 texts for each symbol.'
        Known = 'TimingComposition and TimingCompact only: pauses after a one-word opening (Yes. Well, Listen:) come out too long. Stock Heart shortens them in 24 of 24 pairs.'
        Silence = 'The place of silence is stated for gaps, marks, edges and the last symbol before a mark. Inside words only its amount is known. Writing it into N did not pass qualification.'
    }
}
