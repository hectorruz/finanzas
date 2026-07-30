package com.example.finanzas

object WearProtocol {
    const val VERSION = 1
    const val CHANNEL = "com.example.finanzas/wear_bridge"
    const val ENTRYPOINT = "wearBridgeMain"

    const val COMMAND_PREFIX = "/finanzas/wear/v1/commands/"
    const val RESULT_PREFIX = "/finanzas/wear/v1/results/"
    const val SNAPSHOT_PATH = "/finanzas/wear/v1/snapshot"
    const val REQUEST_SYNC_PATH = "/finanzas/wear/v1/request-sync"
    const val PAYMENT_READER_CONFIG_PATH =
        "/finanzas/wear/v1/payment-reader-config"
    const val PAYMENT_NOTIFICATION_PREFIX =
        "/finanzas/wear/v1/payment-notifications/"
}
