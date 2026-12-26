use crate::api::raster;
use jni::JNIEnv;
use jni::objects::JObject;
use jni::sys::{JNIEnv as Env, jboolean, jint, jobject};
use std::{ptr, slice};

// android/bitmap.h, available since API 8. Pixels stay in Android's original allocation.
#[derive(Default)]
#[repr(C)]
struct Info {
    width: u32,
    height: u32,
    stride: u32,
    format: i32,
    flags: u32,
}

#[link(name = "jnigraphics")]
unsafe extern "C" {
    fn AndroidBitmap_getInfo(env: *mut Env, bitmap: jobject, info: *mut Info) -> i32;
    fn AndroidBitmap_lockPixels(env: *mut Env, bitmap: jobject, pixels: *mut *mut u8) -> i32;
    fn AndroidBitmap_unlockPixels(env: *mut Env, bitmap: jobject) -> i32;
}

struct Pixels {
    env: *mut Env,
    bitmap: jobject,
    data: *mut u8,
    width: usize,
    count: usize,
    channels: usize,
}

impl Pixels {
    fn lock(env: &JNIEnv, bitmap: &JObject) -> Option<Self> {
        let env = env.get_raw();
        let bitmap = bitmap.as_raw();
        let mut info = Info::default();
        if unsafe { AndroidBitmap_getInfo(env, bitmap, &mut info) } != 0 {
            return None;
        }
        let channels = match info.format {
            1 => 4, // RGBA_8888
            8 => 1, // A_8
            _ => return None,
        };
        if info.width.checked_mul(channels)? != info.stride {
            return None;
        }
        let bytes = (info.stride as usize).checked_mul(info.height as usize)?;
        if bytes == 0 || bytes > isize::MAX as usize {
            return None;
        }
        let mut data = ptr::null_mut();
        if unsafe { AndroidBitmap_lockPixels(env, bitmap, &mut data) } != 0 {
            return None;
        }
        Some(Self {
            env,
            bitmap,
            data,
            width: info.width as usize,
            count: bytes / channels as usize,
            channels: channels as usize,
        })
    }

    fn filter<const N: usize>(&self, dst: &mut Self, radius: jint) -> bool {
        if self.channels != N
            || dst.channels != N
            || self.data.is_null()
            || dst.data.is_null()
            || self.data == dst.data
        {
            return false;
        }
        // The caller creates a fresh output. Both dense pixel buffers remain locked for the call.
        let input = unsafe { slice::from_raw_parts(self.data.cast::<[u8; N]>(), self.count) };
        let output = unsafe { slice::from_raw_parts_mut(dst.data.cast::<[u8; N]>(), dst.count) };
        match radius {
            0 => raster::resize(input, self.width, output, dst.width),
            1..=25 if self.width == dst.width && self.count == dst.count => {
                raster::blur(input, self.width, output, radius as usize)
            }
            _ => return false,
        }
        true
    }
}

impl Drop for Pixels {
    fn drop(&mut self) {
        unsafe {
            AndroidBitmap_unlockPixels(self.env, self.bitmap);
        }
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_filterBitmap(
    env: JNIEnv,
    _object: JObject,
    input: JObject,
    output: JObject,
    radius: jint,
) -> jboolean {
    let Some(src) = Pixels::lock(&env, &input) else {
        return 0;
    };
    let Some(mut dst) = Pixels::lock(&env, &output) else {
        return 0;
    };
    if src.channels == 4 {
        src.filter::<4>(&mut dst, radius) as jboolean
    } else {
        src.filter::<1>(&mut dst, radius) as jboolean
    }
}
