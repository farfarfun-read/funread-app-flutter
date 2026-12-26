package com.farfarfun.funread.ui.book.manga.entities

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import com.farfarfun.funread.api.mangaInk

internal fun mangaInkBitmap(toTransform: Bitmap, threshold: Int): Bitmap {
    val outWidth = toTransform.width
    val outHeight = toTransform.height
    val resultBitmap = Bitmap.createBitmap(outWidth, outHeight, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(resultBitmap)
    val paint = Paint()

    val colorMatrix = ColorMatrix()
    colorMatrix.setSaturation(0f)
    val filter = ColorMatrixColorFilter(colorMatrix)
    paint.colorFilter = filter
    canvas.drawBitmap(toTransform, 0f, 0f, paint)

    val pixels = IntArray(outWidth * outHeight)
    resultBitmap.getPixels(pixels, 0, outWidth, 0, 0, outWidth, outHeight)

    mangaInk(pixels, threshold)
    resultBitmap.setPixels(pixels, 0, outWidth, 0, 0, outWidth, outHeight)

    return resultBitmap
}
