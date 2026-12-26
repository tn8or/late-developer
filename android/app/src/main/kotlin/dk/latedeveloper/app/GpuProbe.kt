package dk.latedeveloper.app

import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLExt
import android.opengl.GLES30
import android.os.SystemClock
import dk.latedeveloper.log.GpuResult
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs

/**
 * Draws a 12-megapixel picture on the graphics chip without a screen and reads a few pixels back,
 * much like developing a photo would. OpenGL only: it says nothing about running a model there.
 */
object GpuProbe {
    private const val WIDTH = 4000
    private const val HEIGHT = 3000

    private const val VERTEX = """#version 300 es
        void main() {
            // One triangle that covers the whole picture.
            vec2 corner = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
            gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0);
        }"""

    /** Red goes from dark to light along x. The loop is there to give the chip something to do. */
    private const val FRAGMENT = """#version 300 es
        precision highp float;
        uniform vec2 size;
        out vec4 colour;
        void main() {
            vec2 at = gl_FragCoord.xy / size;
            float value = at.x;
            for (int i = 0; i < 32; i++) value = sqrt(value * value + 0.0001 * at.y) - 0.00005 * at.y / max(value, 0.05);
            colour = vec4(at.x, at.y, clamp(value, 0.0, 1.0), 1.0);
        }"""

    fun run(): GpuResult {
        val start = SystemClock.elapsedRealtime()
        var chip: String? = null
        val error = try {
            withContext {
                chip = GLES30.glGetString(GLES30.GL_RENDERER)
                draw()
            }
            null
        } catch (e: IllegalStateException) {
            e.message
        }
        return GpuResult(SystemClock.elapsedRealtime() - start, chip, error)
    }

    private fun withContext(work: () -> Unit) {
        val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        egl("initialize", EGL14.eglInitialize(display, null, 0, null, 0))
        val configs = arrayOfNulls<EGLConfig>(1)
        val count = IntArray(1)
        val wanted = intArrayOf(
            EGL14.EGL_RENDERABLE_TYPE, EGLExt.EGL_OPENGL_ES3_BIT_KHR,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT, EGL14.EGL_NONE)
        egl("configuration", EGL14.eglChooseConfig(display, wanted, 0, configs, 0, 1, count, 0) && count[0] > 0)
        val context = EGL14.eglCreateContext(display, configs[0], EGL14.EGL_NO_CONTEXT,
            intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0)
        egl("context", context != EGL14.EGL_NO_CONTEXT)
        val surface = EGL14.eglCreatePbufferSurface(display, configs[0],
            intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0)
        try {
            egl("surface", surface != EGL14.EGL_NO_SURFACE)
            egl("make current", EGL14.eglMakeCurrent(display, surface, surface, context))
            work()
        } finally {
            // The display is shared with the app's own window, so it is not terminated.
            EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
            if (surface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, surface)
            EGL14.eglDestroyContext(display, context)
            EGL14.eglReleaseThread()
        }
    }

    /** Everything made here disappears with the context. */
    private fun draw() {
        val texture = IntArray(1)
        GLES30.glGenTextures(1, texture, 0)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texture[0])
        GLES30.glTexStorage2D(GLES30.GL_TEXTURE_2D, 1, GLES30.GL_RGBA8, WIDTH, HEIGHT)
        val frame = IntArray(1)
        GLES30.glGenFramebuffers(1, frame, 0)
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, frame[0])
        GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT0, GLES30.GL_TEXTURE_2D, texture[0], 0)
        check(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER) == GLES30.GL_FRAMEBUFFER_COMPLETE) { "no room for the picture" }

        val program = GLES30.glCreateProgram()
        GLES30.glAttachShader(program, shader(GLES30.GL_VERTEX_SHADER, VERTEX))
        GLES30.glAttachShader(program, shader(GLES30.GL_FRAGMENT_SHADER, FRAGMENT))
        GLES30.glLinkProgram(program)
        val linked = IntArray(1)
        GLES30.glGetProgramiv(program, GLES30.GL_LINK_STATUS, linked, 0)
        check(linked[0] == GLES30.GL_TRUE) { "link: ${GLES30.glGetProgramInfoLog(program)}" }

        GLES30.glUseProgram(program)
        GLES30.glUniform2f(GLES30.glGetUniformLocation(program, "size"), WIDTH.toFloat(), HEIGHT.toFloat())
        GLES30.glViewport(0, 0, WIDTH, HEIGHT)
        GLES30.glDrawArrays(GLES30.GL_TRIANGLES, 0, 3)

        for (x in listOf(WIDTH / 4, WIDTH / 2, WIDTH * 3 / 4)) {
            val pixel = ByteBuffer.allocateDirect(4).order(ByteOrder.nativeOrder())
            GLES30.glReadPixels(x, HEIGHT / 2, 1, 1, GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, pixel)
            val red = pixel.get(0).toInt() and 0xFF
            val expected = x * 255 / WIDTH
            check(abs(red - expected) <= 2) { "wrong picture: red is $red and should be $expected" }
        }
        val glError = GLES30.glGetError()
        check(glError == GLES30.GL_NO_ERROR) { "OpenGL error 0x${glError.toString(16)}" }
    }

    private fun shader(type: Int, source: String): Int {
        val shader = GLES30.glCreateShader(type)
        GLES30.glShaderSource(shader, source)
        GLES30.glCompileShader(shader)
        val compiled = IntArray(1)
        GLES30.glGetShaderiv(shader, GLES30.GL_COMPILE_STATUS, compiled, 0)
        check(compiled[0] == GLES30.GL_TRUE) { "shader: ${GLES30.glGetShaderInfoLog(shader)}" }
        return shader
    }

    private fun egl(step: String, worked: Boolean) =
        check(worked) { "EGL $step failed: 0x${EGL14.eglGetError().toString(16)}" }
}
