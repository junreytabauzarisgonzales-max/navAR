package edu.msutcto.campus_ar

import android.app.Activity
import android.app.Application
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.content.Context
import android.hardware.*
import android.opengl.GLES20.*
import android.opengl.GLES11Ext.GL_TEXTURE_EXTERNAL_OES
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.view.View
import com.google.ar.core.*
import com.google.ar.core.exceptions.UnavailableUserDeclinedInstallationException
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.*
import io.flutter.plugin.platform.*
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
import kotlin.math.*

class CampusArPlugin : FlutterPlugin, ActivityAware {
    private var activity: Activity? = null
    private var availabilityChannel: MethodChannel? = null
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        availabilityChannel = MethodChannel(binding.binaryMessenger, "msutcto/campus_ar/availability").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "check") { result.notImplemented(); return@setMethodCallHandler }
                val currentActivity = activity
                if (currentActivity == null) { result.success("unknown"); return@setMethodCallHandler }
                try {
                    ArCoreApk.getInstance().checkAvailabilityAsync(currentActivity) { availability ->
                        val status = when {
                            availability == ArCoreApk.Availability.SUPPORTED_INSTALLED -> "installed"
                            availability.isSupported -> "needsInstall"
                            availability == ArCoreApk.Availability.UNSUPPORTED_DEVICE_NOT_CAPABLE -> "unsupported"
                            else -> "unknown"
                        }
                        result.success(status)
                    }
                } catch (e: Exception) { result.success("unknown") }
            }
        }
        binding.platformViewRegistry.registerViewFactory("msutcto/campus_ar", object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
            override fun create(context: Context, id: Int, args: Any?): PlatformView = CampusArView(
                activity ?: error("AR requires an Activity"), binding.binaryMessenger, id, args as? Map<*, *> ?: emptyMap<Any, Any>())
        })
    }
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) { availabilityChannel?.setMethodCallHandler(null); availabilityChannel = null }
    override fun onAttachedToActivity(binding: ActivityPluginBinding) { activity = binding.activity }
    override fun onDetachedFromActivity() { activity = null }
    override fun onDetachedFromActivityForConfigChanges() { activity = null }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) { activity = binding.activity }
}

private fun floats(values: FloatArray): FloatBuffer = ByteBuffer.allocateDirect(values.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer().apply { put(values); position(0) }
private fun number(map: Map<*, *>, key: String): Double = (map[key] as? Number)?.toDouble() ?: 0.0
private fun wrap(value: Double) = (value % 360 + 360) % 360
private fun smoothAngle(current: Double, target: Double, alpha: Double) = wrap(current + ((target - current + 540) % 360 - 180) * alpha)

private class CampusArView(private val activity: Activity, messenger: BinaryMessenger, id: Int, args: Map<*, *>) :
    PlatformView, GLSurfaceView.Renderer, SensorEventListener, Application.ActivityLifecycleCallbacks {
    private val surface = GLSurfaceView(activity)
    private val channel = MethodChannel(messenger, "msutcto/campus_ar/$id")
    private val main = Handler(Looper.getMainLooper())
    private val sensors = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var session: Session? = null
    private var anchor: Anchor? = null
    @Volatile private var packet = args
    @Volatile private var heading: Double? = null
    @Volatile private var compassReliable = false
    private var originLat = 0.0
    private var originLng = 0.0
    private var northOffset: Double? = null
    private var alignmentStartedAt = 0L
    private var estimatedGround = false
    private var installAsked = false
    private var installationDeclined = false
    @Volatile private var disposed = false
    private var width = 1
    private var height = 1
    private var lastEvent = 0L
    private var texture = 0
    private var cameraProgram = 0
    private var objectProgram = 0
    private val quad = floats(floatArrayOf(-1f,-1f, 1f,-1f, -1f,1f, 1f,1f))
    private val uv = floats(FloatArray(8))
    private val view = FloatArray(16)
    private val projection = FloatArray(16)
    private val vp = FloatArray(16)
    private val model = FloatArray(16)
    private val mvp = FloatArray(16)
    private data class ModelPart(val vertices: FloatBuffer, val normals: FloatBuffer, val color: FloatArray)
    private fun loadModel(raw: Any?): List<ModelPart> = (raw as? List<*> ?: emptyList<Any>()).map { entry ->
        val part = entry as Map<*, *>
        fun array(value: Any?): FloatArray = when(value) {
            is FloatArray -> value
            is List<*> -> value.map { (it as Number).toFloat() }.toFloatArray()
            else -> error("Invalid model vertex data")
        }
        ModelPart(floats(array(part["positions"])), floats(array(part["normals"])), array(part["color"]))
    }
    private val arrowModel = loadModel(args["arrowModel"])
    private val pinModel = loadModel(args["pinModel"])
    private val animationStart = System.nanoTime()
    init {
        surface.setEGLContextClientVersion(2)
        surface.setEGLConfigChooser(8,8,8,8,16,0)
        surface.setPreserveEGLContextOnPause(true)
        surface.setRenderer(this)
        activity.application.registerActivityLifecycleCallbacks(this)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "suspend" -> { pause(); result.success(null) }
                "update" -> { packet = call.arguments as? Map<*, *> ?: packet; result.success(null) }
                "recalibrate" -> { surface.queueEvent { anchor?.detach(); anchor = null; northOffset = null; alignmentStartedAt = 0L }; result.success(null) }
                else -> result.notImplemented()
            }
        }
        start()
    }
    private fun start() {
        if (disposed || installationDeclined) return
        try {
            if (session == null) {
                // Never invoke installation for an unsupported or unresolved device.
                if (!ArCoreApk.getInstance().checkAvailability(activity).isSupported) {
                    installationDeclined = true
                    emit(mapOf("status" to "AR is not available on this device. Continuing with camera guidance.", "error" to true))
                    return
                }
                if (ArCoreApk.getInstance().requestInstall(activity, !installAsked) == ArCoreApk.InstallStatus.INSTALL_REQUESTED) {
                    installAsked = true; emit(mapOf("status" to "Install Google Play Services for AR, then return.")); return
                }
                session = Session(activity).also { s -> s.configure(Config(s).apply { planeFindingMode = Config.PlaneFindingMode.HORIZONTAL }) }
            }
            session?.resume()
            sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)?.let { sensors.registerListener(this,it,SensorManager.SENSOR_DELAY_GAME) }
            surface.onResume()
        } catch (e: UnavailableUserDeclinedInstallationException) {
            // Only a new, user-initiated camera view should request installation again.
            installationDeclined = true
            emit(mapOf(
                "status" to "AR setup was cancelled. Continuing with camera guidance.",
                "tracking" to false,
                "error" to true
            ))
        } catch (e: Exception) { installationDeclined = true; emit(mapOf("status" to "AR unavailable: ${e.javaClass.simpleName}", "error" to true)) }
    }
    private fun pause() { surface.onPause(); session?.pause(); sensors.unregisterListener(this) }
    override fun getView(): View = surface
    override fun dispose() {
        disposed = true; activity.application.unregisterActivityLifecycleCallbacks(this)
        pause(); anchor?.detach(); session?.close(); session = null; channel.setMethodCallHandler(null)
    }
    override fun onActivityResumed(a: Activity) { if (a == activity) start() }
    override fun onActivityPaused(a: Activity) { if (a == activity) pause() }
    override fun onActivityCreated(a: Activity, b: Bundle?) {}
    override fun onActivityStarted(a: Activity) {}
    override fun onActivityStopped(a: Activity) {}
    override fun onActivitySaveInstanceState(a: Activity, b: Bundle) {}
    override fun onActivityDestroyed(a: Activity) {}
    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) { compassReliable = accuracy >= SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM }
    override fun onSensorChanged(event: SensorEvent) {
        val r=FloatArray(9); SensorManager.getRotationMatrixFromVector(r,event.values)
        // Rear camera looks along -device Z, independent of display rotation.
        val east=-r[2].toDouble(); val north=-r[5].toDouble()
        if (hypot(east,north)<.15 || event.accuracy<SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM) { compassReliable=false; return }
        val p=packet
        val declination=GeomagneticField(number(p,"lat").toFloat(),number(p,"lng").toFloat(),0f,System.currentTimeMillis()).declination
        val target=wrap(Math.toDegrees(atan2(east,north))+declination)
        heading=heading?.let { smoothAngle(it,target,.12) } ?: target; compassReliable=true
    }
    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        cameraProgram=program("attribute vec2 p; attribute vec2 uv; varying vec2 t; void main(){gl_Position=vec4(p,0.,1.);t=uv;}","#extension GL_OES_EGL_image_external : require\nprecision mediump float; uniform samplerExternalOES image; varying vec2 t; void main(){gl_FragColor=texture2D(image,t);}")
        objectProgram=program(
            "uniform mat4 mvp; uniform mat4 model; attribute vec3 p; attribute vec3 n; varying float shade; void main(){gl_Position=mvp*vec4(p,1.); vec3 normal=normalize(mat3(model)*n); shade=.55+.45*abs(dot(normal,normalize(vec3(.4,1.,.5))));}",
            "precision mediump float; varying float shade; uniform vec4 tint; uniform float opacity; uniform float glow; void main(){vec3 color=mix(tint.rgb,vec3(1.,.702,0.),glow);gl_FragColor=vec4(color*mix(shade,1.,glow),tint.a*opacity);}")
        val textures=IntArray(1);glGenTextures(1,textures,0);texture=textures[0];glBindTexture(GL_TEXTURE_EXTERNAL_OES,texture)
        glTexParameteri(GL_TEXTURE_EXTERNAL_OES,GL_TEXTURE_MIN_FILTER,GL_LINEAR);glTexParameteri(GL_TEXTURE_EXTERNAL_OES,GL_TEXTURE_MAG_FILTER,GL_LINEAR)
        glTexParameteri(GL_TEXTURE_EXTERNAL_OES,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE);glTexParameteri(GL_TEXTURE_EXTERNAL_OES,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE)
    }
    override fun onSurfaceChanged(gl: GL10?, w: Int, h: Int) { width=w;height=h;glViewport(0,0,w,h) }
    override fun onDrawFrame(gl: GL10?) {
        val s=session ?: return
        if(disposed) return
        try {
            @Suppress("DEPRECATION") val rotation=activity.windowManager.defaultDisplay.rotation
            s.setDisplayGeometry(rotation,width,height);s.setCameraTextureName(texture)
            val frame=s.update();glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
            frame.transformCoordinates2d(Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES,quad,Coordinates2d.TEXTURE_NORMALIZED,uv)
            glDisable(GL_DEPTH_TEST);glUseProgram(cameraProgram);attribute(cameraProgram,"p",quad,2);attribute(cameraProgram,"uv",uv,2)
            glActiveTexture(GL_TEXTURE0);glBindTexture(GL_TEXTURE_EXTERNAL_OES,texture);glUniform1i(glGetUniformLocation(cameraProgram,"image"),0);glDrawArrays(GL_TRIANGLE_STRIP,0,4)
            val camera=frame.camera;val p=packet;val bearing=number(p,"bearing")
            val device=(p["deviceHeading"] as? Number)?.toDouble() ?: heading.takeIf { compassReliable }
            val points = p["arrows"] as? List<*> ?: emptyList<Any>()
            val showPin = p["showArrivalPin"] == true
            val fixAge = System.currentTimeMillis() - number(p,"timestamp").toLong()
            val status=when {
                fixAge !in -5000L..15000L || (anchor == null && fixAge > 5000L) -> "Finding your current location"
                camera.trackingState!=TrackingState.TRACKING -> "Move slowly to restore AR tracking"
                number(p,"accuracy").let { !it.isFinite() || it <= 0 || it > 15 } -> "Improving GPS for walkway arrows. Try an open area."
                points.isEmpty() && !showPin -> "Move near the highlighted walkway to see AR arrows."
                anchor==null && device==null -> "Hold the phone upright to get your heading"
                else -> null
            }
            if(status!=null) { alignmentStartedAt = 0L; report(status,false,null,device,bearing);return }
            if(anchor==null) {
                val pose=camera.pose;val forward=pose.rotateVector(floatArrayOf(0f,0f,-1f))
                if (hypot(forward[0].toDouble(), forward[2].toDouble()) < .15) {
                    report("Hold the phone upright to align with the walkway",false,null,device,bearing);return
                }
                val worldHeading=Math.toDegrees(atan2(forward[0].toDouble(),-forward[2].toDouble()))
                val targetOffset=wrap(worldHeading-device!!)
                val floor=s.getAllTrackables(Plane::class.java).filter { plane ->
                    plane.type==Plane.Type.HORIZONTAL_UPWARD_FACING && plane.trackingState==TrackingState.TRACKING && plane.subsumedBy==null &&
                    pose.ty()-plane.centerPose.ty() in .6f..2.6f && hypot((pose.tx()-plane.centerPose.tx()).toDouble(),(pose.tz()-plane.centerPose.tz()).toDouble())<6
                }.minByOrNull { abs(pose.ty() - it.centerPose.ty() - 1.5f) }
                val now = System.nanoTime()
                if (alignmentStartedAt == 0L) alignmentStartedAt = now
                if (floor == null && now - alignmentStartedAt < 2_000_000_000L) {
                    report("Aligning arrows with the walkway…",false,null,device,bearing);return
                }
                // A uniform walkway may never yield a plane. Estimate camera
                // height once, then keep the same ARCore anchor as the phone moves.
                estimatedGround = floor == null
                val floorY = floor?.centerPose?.ty() ?: pose.ty() - 1.5f
                anchor=s.createAnchor(Pose.makeTranslation(pose.tx(),floorY,pose.tz()))
                originLat=number(p,"lat");originLng=number(p,"lng");northOffset=targetOffset
            }
            if(anchor?.trackingState!=TrackingState.TRACKING) { report("Ground tracking paused — scan the ground",false,null,device,bearing);return }
            // Keep north registration fixed until Realign; turning the camera
            // must not swivel the trail around its ground anchor.
            camera.getViewMatrix(view,0);camera.getProjectionMatrix(projection,0,.1f,10000f);Matrix.multiplyMM(vp,0,projection,0,view,0)
            glEnable(GL_DEPTH_TEST);glEnable(GL_BLEND);glBlendFunc(GL_SRC_ALPHA,GL_ONE_MINUS_SRC_ALPHA)
            val time=(System.nanoTime()-animationStart)/1e9
            var arrowVisible=false
            points.forEach { raw ->
                val point=raw as? Map<*,*> ?: return@forEach
                val opacity=(point["opacity"] as? Number)?.toFloat()?.coerceIn(0f,1f) ?: 1f
                if (opacity <= 0f) return@forEach
                // A -Z-facing model uses world yaw = -(geographic bearing + north registration).
                // Camera projection then yields bearing - device heading, without applying heading twice.
                val pointYaw=-Math.toRadians(wrap(number(point,"bearing")+northOffset!!))
                val pointRotation=Pose.makeRotation(0f,sin(pointYaw/2).toFloat(),0f,cos(pointYaw/2).toFloat())
                val position=world(number(point,"lat"),number(point,"lng"),.95f)
                draw(arrowModel,position,anchor!!.pose.compose(pointRotation),opacity=opacity,glow=if(number(point,"turn")>0) .9f else 0f)
                if (project(position)?.all { it in 0.0..1.0 } == true && arrowModel.isNotEmpty()) arrowVisible=true
            }
            var pinScreen: List<Double>? = null
            if (showPin) {
                val dest=p["destination"] as? Map<*,*> ?: emptyMap<Any,Any>()
                val point=world(number(dest,"lat"),number(dest,"lng"),1.1f)
                val pinYaw=time*2*PI/16
                val pinRotation=Pose.makeRotation(0f,sin(pinYaw/2).toFloat(),0f,cos(pinYaw/2).toFloat())
                val arrived=p["arrived"]==true
                val pulse=(.5+.5*sin(time*3)).toFloat()
                if(arrived) {
                    glDepthMask(false)
                    draw(pinModel,point,pinRotation,opacity=.15f+.15f*pulse,glow=1f,scale=1.08f+.04f*pulse)
                    glDepthMask(true)
                }
                draw(pinModel,point,pinRotation,glow=if(arrived) .7f+.3f*pulse else 0f,scale=if(arrived) 1f+.04f*pulse else 1f)
                pinScreen=project(floatArrayOf(point[0],point[1]+.9f,point[2]))
            }
            val aligned = if (estimatedGround) "Arrows anchored · walkway height estimated" else "Arrows anchored to the walkway"
            report(aligned,true,pinScreen,device,bearing,arrowVisible)
        } catch(e:Exception) { emit(mapOf("status" to "AR tracking unavailable: ${e.javaClass.simpleName}", "error" to true)) }
    }
    private fun world(lat:Double,lng:Double,y:Float):FloatArray {
        val north=Math.toRadians(lat-originLat)*6371000;val east=Math.toRadians(lng-originLng)*6371000*cos(Math.toRadians(originLat));val a=Math.toRadians(northOffset!!);val base=anchor!!.pose
        return base.transformPoint(floatArrayOf((east*cos(a)+north*sin(a)).toFloat(),y,(east*sin(a)-north*cos(a)).toFloat()))
    }
    private fun project(point:FloatArray):List<Double>? {
        val clip=FloatArray(4);Matrix.multiplyMV(clip,0,vp,0,floatArrayOf(point[0],point[1],point[2],1f),0)
        if(clip[3]<=0 || abs(clip[2])>clip[3]) return null
        return listOf((clip[0]/clip[3]+1).toDouble()/2,(1-clip[1]/clip[3]).toDouble()/2)
    }
    private fun draw(parts:List<ModelPart>,point:FloatArray,rotation:Pose,opacity:Float = 1f,glow:Float=0f,scale:Float=1f) {
        rotation.toMatrix(model,0);model[12]=point[0];model[13]=point[1];model[14]=point[2]
        Matrix.scaleM(model,0,scale,scale,scale)
        Matrix.multiplyMM(mvp,0,vp,0,model,0)
        glUseProgram(objectProgram)
        glUniform1f(glGetUniformLocation(objectProgram,"opacity"),opacity)
        glUniform1f(glGetUniformLocation(objectProgram,"glow"),glow)
        glUniformMatrix4fv(glGetUniformLocation(objectProgram,"mvp"),1,false,mvp,0)
        glUniformMatrix4fv(glGetUniformLocation(objectProgram,"model"),1,false,model,0)
        for(part in parts) {
            glUniform4fv(glGetUniformLocation(objectProgram,"tint"),1,part.color,0)
            attribute(objectProgram,"p",part.vertices,3);attribute(objectProgram,"n",part.normals,3)
            glDrawArrays(GL_TRIANGLES,0,part.vertices.capacity()/3)
        }
    }
    private fun report(status:String,tracking:Boolean,screen:List<Double>?,device:Double?,bearing:Double,arrowVisible:Boolean=false) {
        val now=System.currentTimeMillis();if(now-lastEvent<100)return;lastEvent=now
        emit(mapOf("status" to status,"tracking" to tracking,"arrowVisible" to arrowVisible,"screen" to screen,"deviceHeading" to device,"relativeYaw" to device?.let { wrap(bearing-it) }))
    }
    private fun emit(data:Map<String,Any?>) {main.post {if(!disposed)channel.invokeMethod("frame",data)}}
    private fun attribute(program:Int,name:String,data:FloatBuffer,count:Int) {val location=glGetAttribLocation(program,name);data.position(0);glVertexAttribPointer(location,count,GL_FLOAT,false,0,data);glEnableVertexAttribArray(location)}
    private fun program(vertex:String,fragment:String):Int {
        fun shader(type:Int,source:String):Int {val shader=glCreateShader(type);glShaderSource(shader,source);glCompileShader(shader);val ok=IntArray(1);glGetShaderiv(shader,GL_COMPILE_STATUS,ok,0);check(ok[0]!=0){glGetShaderInfoLog(shader)};return shader}
        val v=shader(GL_VERTEX_SHADER,vertex);val f=shader(GL_FRAGMENT_SHADER,fragment);val p=glCreateProgram();glAttachShader(p,v);glAttachShader(p,f);glLinkProgram(p);glDeleteShader(v);glDeleteShader(f);return p
    }
}
