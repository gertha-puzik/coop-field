Shader "Elysia/TrialTerrain"
{
    Properties
    {
        _MainTex ("Map", 2D) = "white" {}
        _Painted ("Painted", Float) = 0
    }
    SubShader
    {
        Tags { "RenderType"="TransparentCutout" "Queue"="AlphaTest" }
        Cull Off
        Pass
        {
            CGPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float _Painted;
            struct Attributes
            {
                float4 vertex : POSITION;
                float2 uv : TEXCOORD0;
                float4 color : COLOR;
            };
            struct Varyings
            {
                float4 position : SV_POSITION;
                float2 uv : TEXCOORD0;
                float4 color : COLOR;
            };
            Varyings Vert(Attributes input)
            {
                Varyings output;
                output.position = UnityObjectToClipPos(input.vertex);
                output.uv = input.uv;
                output.color = input.color;
                return output;
            }
            fixed4 Frag(Varyings input) : SV_Target
            {
                if (_Painted > 0.5)
                {
                    fixed4 paint = tex2D(_MainTex, input.uv);
                    clip(paint.a - 0.5);
                    return fixed4(lerp(paint.rgb, input.color.rgb, input.color.a), 1);
                }
                return fixed4(input.color.rgb, 1);
            }
            ENDCG
        }
    }
}
