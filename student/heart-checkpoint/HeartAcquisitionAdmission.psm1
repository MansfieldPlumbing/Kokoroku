using module ./HeartTerminalRelease.psm1
#requires -Version 7.7

enum HeartAdmissionStatus {
    Unresolved = 0
    Rejected = 1
    ExperimentalAdmitted = 2
}

class HeartAcquisitionAdmission {
    [string] $AcquisitionId
    [string] $Version
    [HeartAdmissionStatus] $Status
    [string] $TargetContext
    [string] $BaseCommit
    [string] $TeacherModelDigest
    [string[]] $AcquisitionCorpus
    [string[]] $PolicySelectionCorpus
    [string[]] $FreshEvaluationCorpus
    [HeartTerminalReleasePolicy] $Policy
    [psobject[]] $SupportingObservations
    [psobject[]] $Counterexamples
    [psobject] $RegressionResults
    [string] $DecisionRationale
}

function New-HeartAcquisitionAdmission {
    param(
        [Parameter(Mandatory)][string] $AcquisitionId,
        [Parameter(Mandatory)][string] $Version,
        [Parameter(Mandatory)][HeartAdmissionStatus] $Status,
        [Parameter(Mandatory)][string] $TargetContext,
        [Parameter(Mandatory)][string] $BaseCommit,
        [Parameter(Mandatory)][string] $TeacherModelDigest,
        [Parameter(Mandatory)][string[]] $AcquisitionCorpus,
        [Parameter(Mandatory)][string[]] $PolicySelectionCorpus,
        [Parameter(Mandatory)][string[]] $FreshEvaluationCorpus,
        [Parameter(Mandatory)][HeartTerminalReleasePolicy] $Policy,
        [Parameter(Mandatory)][psobject[]] $SupportingObservations,
        [Parameter(Mandatory)][psobject[]] $Counterexamples,
        [Parameter(Mandatory)][psobject] $RegressionResults,
        [Parameter(Mandatory)][string] $DecisionRationale
    )
    $rec = [HeartAcquisitionAdmission]::new()
    $rec.AcquisitionId = $AcquisitionId
    $rec.Version = $Version
    $rec.Status = $Status
    $rec.TargetContext = $TargetContext
    $rec.BaseCommit = $BaseCommit
    $rec.TeacherModelDigest = $TeacherModelDigest
    $rec.AcquisitionCorpus = $AcquisitionCorpus
    $rec.PolicySelectionCorpus = $PolicySelectionCorpus
    $rec.FreshEvaluationCorpus = $FreshEvaluationCorpus
    $rec.Policy = $Policy
    $rec.SupportingObservations = $SupportingObservations
    $rec.Counterexamples = $Counterexamples
    $rec.RegressionResults = $RegressionResults
    $rec.DecisionRationale = $DecisionRationale
    return $rec
}

Export-ModuleMember -Function New-HeartAcquisitionAdmission
