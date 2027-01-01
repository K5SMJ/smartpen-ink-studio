import Testing

@Test func classicFramesHandleFragmentationAndRejectInvalidInput() throws {
    try ProtocolChecks.classicFraming()
}

@Test func classicPageIdentificationPreservesIDs() throws {
    try ProtocolChecks.classicPageIdentification()
}

@Test func classicNotebookFiltersMatchSDK() throws {
    try ProtocolChecks.classicNotebookFilterPayloads()
}

@Test func classicSettingsMatchSDKAndValidateReadback() throws {
    try ProtocolChecks.classicSettings()
}

@Test func characteristicActionsAreAllowlistedByService() throws {
    try ProtocolChecks.characteristicAllowlist()
}

@Test func allNotebooksCommandMatchesLegacySDK() throws {
    try ProtocolChecks.allNotebooksCommand()
}

@Test func initializationWaitsForNotificationSubscriptions() throws {
    try ProtocolChecks.initializationWaitsForSubscriptions()
}

@Test func readyUsesLegacyDiscoveryOrder() throws {
    try ProtocolChecks.readyFollowsLegacyDiscovery()
}

@Test func passwordResponseUsesExplicitPINAndAvoidsResetThreshold() throws {
    try ProtocolChecks.passwordResponseSafety()
}

@Test func lateReadyRequestAndWaitingDiagnostics() throws {
    try ProtocolChecks.lateReadyAndWaitingDiagnostics()
}

@Test func notificationPayloadsAreFormattedAsHex() throws {
    try ProtocolChecks.notificationPayloadFormatting()
}

@Test func malformedOrNotReadyRequestsDoNotWrite() throws {
    try ProtocolChecks.malformedAndNotReadyRequests()
}

@Test func statusRequiresCompleteFieldsAndPreservesRawValues() throws {
    try ProtocolChecks.statusFields()
}

@Test func clockSynchronizationMatchesLegacySDK() throws {
    try ProtocolChecks.clockSynchronization()
}

@Test func offlineListDecodesAllSectionsAndRejectsMalformedPackets() throws {
    try ProtocolChecks.offlineListPackets()
}

@Test func transportErrorsPropagate() throws {
    try ProtocolChecks.transportError()
}

@Test func losslessOfflinePageDecoding() throws {
    try HandwritingChecks.decoder()
}

@Test func verifiedIncrementalArchive() throws {
    try HandwritingChecks.archival()
}

@Test func offlineTransferAndCompression() throws {
    try HandwritingChecks.transferAndZIP()
}

@Test func inkSelectionAndColors() throws {
    try HandwritingChecks.inkColorsAndSelection()
}

@Test func inkDeletion() throws {
    try HandwritingChecks.inkDeletion()
}

@Test func inkSequence() throws {
    try HandwritingChecks.inkSequence()
}

@Test func backup() throws {
    try HandwritingChecks.backup()
}

@Test func export() throws {
    try HandwritingChecks.export()
}

@Test func canvasZoomAndPan() throws {
    try HandwritingChecks.canvasZoomAndPan()
}

@Test func pageMultipleSelection() throws {
    try HandwritingChecks.pageSelection()
}

@Test func portablePageFixture() throws {
    try HandwritingChecks.portableFixture()
}

@Test func extraPenBackup() throws {
    try HandwritingChecks.penBackup()
}

@Test func automaticPINSafety() throws {
    try HandwritingChecks.automaticPIN()
}

@Test func rememberedPINStorage() throws {
    try HandwritingChecks.pinStorage()
}

@Test func earlierDataIsCopiedOnce() throws {
    try HandwritingChecks.folderMigration()
}

@Test func genericAndImportedPaper() throws {
    try HandwritingChecks.paperCatalog()
}

@Test func archiveFormatVersion() throws {
    try HandwritingChecks.archiveVersion()
}

@Test func penSelectionSwitchingReconnectionAndPrivacy() throws {
    try PenSelectionChecks.selection()
    try PenSelectionChecks.switching()
    try PenSelectionChecks.reconnection()
    try PenSelectionChecks.privacy()
}

@Test func livePointTimingAndPressure() throws {
    try HandwritingChecks.live()
}

@Test func playbackPauseLimitsPreserveWritingTiming() throws {
    try HandwritingChecks.playback()
}

@Test func thicknessAndCalligraphySharePressureScaling() throws {
    try HandwritingChecks.rendering()
}

@Test func notebookGroupingRetainsSectionAndOwner() throws {
    try HandwritingChecks.notebookGrouping()
}

@Test func fullPaperGeometryRetainsMarginsAndZoomScale() throws {
    try HandwritingChecks.paperGeometry()
}

@Test func envelopeTapsAreRecognized() throws {
    try HandwritingChecks.envelopeTap()
}

@Test func paperSettingsAreKeptPerNotebook() throws {
    try HandwritingChecks.paperSettings()
}

@Test func lineStylesAreExclusiveToEachNotebook() throws {
    try HandwritingChecks.notebookLineStyles()
}

@Test func bookSpreadsRespectCatalogBoundsAndParity() throws {
    try HandwritingChecks.bookSpreads()
}

@Test func presentationTurnsWithPageFaces() throws {
    try HandwritingChecks.presentationHold()
}

@Test func notebookFramingMatchesBinding() throws {
    try HandwritingChecks.bookFrames()
}

@Test func recognizedTextKeepsCorrections() throws {
    try HandwritingChecks.recognizedText()
}
