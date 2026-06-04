Shader "Custom/Cloud Parallax" 
{
	Properties {
		_Color("Color",Color) = (1,1,1,1)
		_MainTex("MainTex",2D)="white"{}
		_Alpha("Alpha", Range(0,1)) = 0.5
		_Height("Displacement Amount",range(0,1)) = 0.15
		_HeightAmount("Turbulence Amount",range(0,2)) = 1
		_HeightTileSpeed("Turbulence Tile&Speed",Vector) = (1.0,1.0,0.05,0.0)
		_LightIntensity ("Ambient Intensity", Range(0,3)) = 1.0
		[Toggle] _UseFixedLight("Use Fixed Light", Int) = 1
		_FixedLightDir("Fixed Light Direction", Vector) = (0.981, 0.122, -0.148, 0.0)

	}

	CGINCLUDE
	ENDCG

	SubShader 
	{
		LOD 300		
        Tags 
		{
			//忽略投影效果
            "IgnoreProjector"="True"
			//渲染队列（顺序）
            "Queue"="Transparent-50"
			//引擎会按透明物体的规则处理（如关闭深度写入、启用混合）
            "RenderType"="Transparent"
			//"RenderType"="Opaque"
        }

		Pass
		{
		    Name "FORWARD"
            Tags 
			{
                "LightMode"="ForwardBase"
            }
			//实现云层的半透明效果，
			//Alpha=0.5 的云层会混合 50% 自身颜色 + 50% 背景颜色，呈现通透感；
			Blend SrcAlpha OneMinusSrcAlpha
			//ZWrite Off
			Cull Off

			CGPROGRAM
			#pragma vertex vert
			#pragma fragment frag

			//启用 AutoLight.cginc/Lighting.cginc 中针对 ForwardBase 
			//光照模式的代码（如阴影采样、光照衰减），保证光照函数正常工作。
			#define UNITY_PASS_FORWARDBASE
			#include "UnityCG.cginc"
			#include "AutoLight.cginc"
			#include "Lighting.cginc"

			
			#pragma multi_compile_fwdbase
            #pragma target 3.0

			sampler2D _MainTex;
			float4 _MainTex_ST;
			half _Height;
			float4 _HeightTileSpeed;
			half _HeightAmount;
			half4 _Color;
			half _Alpha;
			half _LightIntensity;

			half4 _LightingColor;
			half4 _FixedLightDir;
			half _UseFixedLight;

			struct v2f 
			{
				float4 pos : SV_POSITION;
				float2 uv : TEXCOORD0;
				float3 normalDir : TEXCOORD1;
				float3 viewDir : TEXCOORD2;
				float4 posWorld : TEXCOORD3;
				float2 uv2 : TEXCOORD4;
				float4 color : TEXCOORD5;
				UNITY_FOG_COORDS(7)
			};

			v2f vert (appdata_full v) 
			{
				v2f o;
				o.pos = UnityObjectToClipPos(v.vertex);
				//用frac让时间能在0-1之间循环
				o.uv = TRANSFORM_TEX(v.texcoord,_MainTex) + frac(_Time.y*_HeightTileSpeed.zw);
				o.uv2 = v.texcoord * _HeightTileSpeed.xy;
				o.posWorld = mul(unity_ObjectToWorld, v.vertex);
				o.normalDir = UnityObjectToWorldNormal(v.normal);
				TANGENT_SPACE_ROTATION;
				o.viewDir = mul(rotation, ObjSpaceViewDir(v.vertex));
				o.color = v.color;
				//对雾效的计算用宏
				UNITY_TRANSFER_FOG(o,o.pos);
				return o;
			}

			float4 frag(v2f i) : COLOR
			{
				//转换成 相机 → 顶点
				float3 viewRay=normalize(i.viewDir*-1);
				viewRay.z=abs(viewRay.z)+0.2;
				viewRay.xy *= _Height;

				float3 shadeP = float3(i.uv,0);
				float3 shadeP2 = float3(i.uv2,0);


				float linearStep = 16;

				float4 T = tex2D(_MainTex, shadeP2.xy);
				float h2 = T.a * _HeightAmount;

				float3 lioffset = viewRay / (viewRay.z * linearStep);
				//计算云层深度值
				float d = 1.0 - tex2Dlod(_MainTex, float4(shadeP.xy,0,0)).a * h2;
				float3 prev_d = d;
				float3 prev_shadeP = shadeP;
				while(d > shadeP.z)
				{
					prev_shadeP = shadeP;
					shadeP += lioffset;
					prev_d = d;
					d = 1.0 - tex2Dlod(_MainTex, float4(shadeP.xy,0,0)).a * h2;
				}
				float d1 = d - shadeP.z;
				float d2 = prev_d - prev_shadeP.z;
				float w = d1 / (d1 - d2);
				shadeP = lerp(shadeP, prev_shadeP, w);

				half4 c = tex2D(_MainTex,shadeP.xy) * T * _Color;
				half Alpha = lerp(c.a, 1.0, _Alpha) * i.color.r;

				float3 normal = normalize(i.normalDir);
				//兼顾 “场景动态光照” 和 “美术可控的固定光照”
				//，既保留 Unity 场景光源的灵活性，
				//又能让美术 / 开发者手动控制光照效果，避免纯动态光照的不可控性。
				half3 lightDir1 = normalize(_FixedLightDir.xyz);
				half3 lightDir2 = UnityWorldSpaceLightDir(i.posWorld);
				half3 lightDir = lerp(lightDir2, lightDir1, _UseFixedLight);
				float NdotL = max(0,dot(normal,lightDir));
				half3 lightColor = _LightColor0.rgb;
				//+ 1.0：叠加环境光 / 自发光（这里是简单的 “基础亮度”，相当于 ambient=1.0）；
				//比如 NdotL=0 时，颜色 = 基础色 ×1.0（纯环境光）；
				//NdotL=1 时，颜色 = 基础色 ×(光源色 + 1.0)（光照 + 环境光）；

                fixed3 finalColor = c.rgb*(NdotL*lightColor + 1.0);
                return half4(finalColor.rgb,Alpha);
			}
		ENDCG
		}
	}


	//这里指的是不处理遮挡逻辑
	// no occlusion
	SubShader 
	{
		//LOD根据模型距离相机的远近来决定模型的细节
		//LOD越大细节越多，LOD越小，细节越少
		LOD 200		
        Tags 
		{
            "IgnoreProjector"="True"
            "Queue"="Transparent-50"
            "RenderType"="Transparent"
        }

		Pass
		{
		    Name "FORWARD"
            Tags 
			{
                "LightMode"="ForwardBase"
            }
			Blend SrcAlpha OneMinusSrcAlpha
			//ZWrite Off
			Cull Off

			CGPROGRAM
			#pragma vertex vert
			#pragma fragment frag

			#define UNITY_PASS_FORWARDBASE
			#include "UnityCG.cginc"
			#include "AutoLight.cginc"
			#include "Lighting.cginc"

			#pragma multi_compile_fog
			#pragma multi_compile_fwdbase
            #pragma target 3.0

			sampler2D _MainTex;
			float4 _MainTex_ST;
			half _Height;
			float4 _HeightTileSpeed;
			half _HeightAmount;
			half4 _Color;
			half _LightIntensity;
			half _Alpha;

			half _DirectLightAmount;
			half4 _LightingColor;
			half4 _FixedLightDir;
			half _UseFixedLight;

			struct v2f 
			{
				float4 pos : SV_POSITION;
				float2 uv : TEXCOORD0;
				float3 normalDir : TEXCOORD1;
				float3 viewDir : TEXCOORD2;
				float4 posWorld : TEXCOORD3;
				float2 uv2 : TEXCOORD4;
				float4 color : TEXCOORD5;
				UNITY_FOG_COORDS(7)

			};

			v2f vert (appdata_full v) 
			{
				v2f o;
				o.pos = UnityObjectToClipPos(v.vertex);
				o.uv = TRANSFORM_TEX(v.texcoord,_MainTex) + frac(_Time.y*_HeightTileSpeed.zw);
				o.uv2 = v.texcoord * _HeightTileSpeed.xy;
				o.posWorld = mul(unity_ObjectToWorld, v.vertex);
				o.normalDir = UnityObjectToWorldNormal(v.normal);
				TANGENT_SPACE_ROTATION;
				o.viewDir = mul(rotation, ObjSpaceViewDir(v.vertex));
				o.color = v.color;

				UNITY_TRANSFER_FOG(o,o.pos);
				return o;
			}

			float4 frag(v2f i) : COLOR
			{
				float3 viewRay=normalize(i.viewDir*-1);
				//0.42的一个hack的值，是为了防止摄像机向量V和法向量N夹角过大。
				//本身精度足够是不需要这个值的，但是为了减少迭代次数必须加上这个值。
				viewRay.z=abs(viewRay.z)+0.42;
				viewRay.xy *= _Height;

				float3 shadeP = float3(i.uv,0);
				float3 shadeP2 = float3(i.uv2,0);

				float4 T = tex2D(_MainTex,shadeP2.xy);
				float h2 = T.a * _HeightAmount;

				//单次步进直接计算
				float3 sioffset = viewRay / viewRay.z;//最大偏移量
				float d = 1.0 - tex2Dlod(_MainTex, float4(shadeP.xy,0,0)).a * h2;
				//最终 UV 偏移量 = 最大偏移量 × 深度系数
				//通过d的大小，让 “凸起处少偏移、凹陷处多偏移”，模拟 3D 凹凸，
				shadeP += sioffset * d;

				half4 c = tex2D(_MainTex,shadeP.xy) * T * _Color;
				//乘以顶点颜色的 R 通道
				//（美术可在建模软件中给云层边缘顶点设低 R 值，让边缘更透明）。
				half Alpha = lerp(c.a, 1.0, _Alpha) * i.color.r;

				float3 normal = normalize(i.normalDir);
				half3 lightDir1 = normalize(_FixedLightDir.xyz);
				half3 lightDir2 = UnityWorldSpaceLightDir(i.posWorld);
				half3 lightDir = lerp(lightDir2, lightDir1, _UseFixedLight);
				float NdotL = max(0,dot(normal,lightDir));

				//	- step(a,b)：如果 b>a，返回 1；否则返回 0；
				//- 判断_LightingColor的 Alpha 是否 > 0.1（是否有有效光源）。
				fixed initFactor = step(0.1, _LightingColor.a);
				_DirectLightAmount = lerp(1.0, _DirectLightAmount, initFactor);
				half3 lightColor = _LightColor0.rgb * _DirectLightAmount;

                fixed3 finalColor = c.rgb*(NdotL*lightColor + unity_AmbientEquator.rgb);
				UNITY_APPLY_FOG(i.fogCoord, finalColor);
                return half4(finalColor.rgb,Alpha);
			}
		ENDCG
		}
	}

	FallBack "Diffuse"
}
