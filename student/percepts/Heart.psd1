@{
    Schema = 1
    Voice = 'af_heart'
    Qualification = 'Provisional'
    Precision = 'Float32'
    ByteOrder = 'LittleEndian'
    DurationHz = 40
    FieldHz = 80
    SourceArchiveSHA256 = 'E7778E165DAC4C1578917C47C5C1C94205AC174C7C0B1A049523C9B239D8F4DA'
    # Shape lists the Int32 dimensions immediately after the four-byte format tag.
    Generator = @{
        Prefix = 'decoder.module.generator.'
        Tensors = 303
        Elements = 19667510
        SHA256 = '496DBA118D1A58F5F3DB2EFC88DBDC216E0483FC89FE6E47EE1F2C53F18AD1E4'
    }
    Assets = @{
        'Phonemizer.dll' = '0E42E746E5B076874CFD2BB1D79DC1BE694633901B39D12C8D393B46AFA6781B'
        'PhonicsStatistics.txt' = '9FB6338EFA4B3750A017F50C20CCACCC17C6ACECFB01E41137EC382CF13C3781'
        'HeartStyle.bin' = '30DAF9BD0E322352EEE4ADF65D9B2F2ED8AC344248F6353A26ADE3EE9A6C755F'
        'config.json' = '5ABB01E2403B072BF03D04FDE160443E209D7A0DAD49A423BE15196B9B43C17F'
        'Kokoro.OfflineRender.dll' = 'BBEC406C4BF75ABA9CDFDE90FA7DF64037C5A3AF9192C2F79ED92DF8FF2688AD'
    }
    Tables = @(
        @{
            Name = 'Context'
            Path = 'Native-Prosody/prior/results/fold1-encoder.fce'
            Format = 'FCE1'
            Shape = @(7604, 1024)
            SHA256 = 'D686BA8498B3638332BDA0C95D78BB474A51B5B086060954F2FD5F72AFC92C91'
        }
        @{
            Name = 'Field'
            Path = 'Native-Prosody/prior/results/fold1-sparse128.fsp'
            Format = 'FSP1'
            Shape = @(2576, 512, 128)
            SHA256 = '9F9BAC1DE83DC6ED8D25A49170CC2E22F9C4E1A33BC7386622E331CEBECEBD0C'
        }
        @{
            Name = 'Duration'
            Path = 'Kokoroku-Acquisition/models/expanded-duration.fpr'
            Format = 'FPR1'
            Shape = @(10584, 1)
            SHA256 = 'FF1675DEF3DB29583AE5E15C968ABB15EAFE5B4A39D6D1212C5BE01F8D8CE16C'
        }
        @{
            Name = 'Motion'
            Path = 'Kokoroku-Acquisition/models/expanded-motion.fpr'
            Format = 'FPR1'
            Shape = @(17570, 2)
            SHA256 = '30F41544D3900CBFD77FE3A18DD32BE6940AA82641E8113F452EF7659A68C022'
        }
    )
    # BEGIN RELEASE METADATA (excluded from the existing package content ID)
    Release = @{
        Archive = 'Kokoroku-Device-Continuation.zip'
        Checkpoint = 'kokoro-v1_0.pth'
        CheckpointRevision = 'f3ff3571791e39611d31c381e3a41a3af07b4987'
        PSCRevision = '8e0b03b639e72c255745a2f4422177ecb95f3f5e'
        PSCSHA256 = 'B8BA551777EBA52E487CF258476C9DD4A04695AAC8B0D955C37FDFF2F83476A9'
        PowerShellVersion = '7.7.0'
        PowerShellRevision = '13593f6a5308ab207b70843e38b0891b124ff7bd'
        PowerShellSHA256 = 'F2833E07A5A7D59153FFC63DB83BD6B62F6C63FFD8B5B5099A2FEADF6B605336'
        Outputs = @{
            'StudentProsody.dll' = 'FB2651A9A14AA453D6E3D52AE286D215BC286CAE46DCEE71C5EEBEB11592A741'
            'windows/Kokoroku.dll' = '86469EE83815131A83C4C5BD0C98F3784538A4F7484086B6440344FFC28D2097'
            'windows/Kokoroku.ps1' = 'C87E7060C947BFD8D2F8BF59CBAC9B8CBE50744C6712068DE476FF1D0659B0AD'
            'android-frontend/Kokoroku.dll' = '05CAA4ABFC45401AE9A6DF5A7DF60A6D90C131DA8B6A7E727549BE0E4C35B3A8'
        }
        # These assets support separate device qualification.
        AndroidDevice = @{
            'Android-Resident-Generator.dll' = '2BA5870F58C2171ABBD84E74754A6AF52617AD62B1AB7EBB8383020762B9585C'
            'Android-Diagnostic-Host.apk' = '8971F00E46701CDBEAA41F42BA1294F90359ECCEEF0877AEBD830F00F89C41EB'
            'Android-ScaleFixture.json' = '3C90FC30FB29C7FCAFD392A9A5774C9DDDEFE6139311CF0B3D4DC31BCEDE250A'
        }
    }
    # END RELEASE METADATA
}
