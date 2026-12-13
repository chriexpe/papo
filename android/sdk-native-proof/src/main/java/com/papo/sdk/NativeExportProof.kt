package com.papo.sdk

import com.papo.sdk.generated.FfiConverterTypeFfiNativeServices
import com.papo.sdk.generated.FfiNativeServices
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** The production native services of this image, for a proof client that exports with them. */
internal object NativeExportProof {
    suspend fun services(): FfiNativeServices =
        withContext(Dispatchers.IO) {
            System.loadLibrary("papo_sdk_android")
            FfiConverterTypeFfiNativeServices.lift(nativeServices())
        }

    @JvmStatic private external fun nativeServices(): Long
}
