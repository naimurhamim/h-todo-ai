package com.htodoai.h_todo_ai

import androidx.core.content.FileProvider

/**
 * Dedicated FileProvider for sharing downloaded release APKs with the Android package installer
 * without colliding with plugin FileProvider declarations during manifest merging.
 */
class ApkInstallerFileProvider : FileProvider()
