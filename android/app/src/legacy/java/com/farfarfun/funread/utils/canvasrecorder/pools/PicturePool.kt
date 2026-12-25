package com.farfarfun.funread.utils.canvasrecorder.pools

import android.graphics.Picture
import com.farfarfun.funread.utils.objectpool.BaseObjectPool

class PicturePool : BaseObjectPool<Picture>(64) {

    override fun create(): Picture = Picture()

}
