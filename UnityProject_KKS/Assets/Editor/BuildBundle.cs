using System.IO;
using UnityEditor;
using UnityEngine;

/// <summary>
/// SpreadWave 打包脚本 (Koikatsu Sunshine / Unity 2019.4.9f1)
/// 命令行:
///   Unity.exe -batchmode -nographics -quit -projectPath &lt;工程&gt; -executeMethod BuildBundle.Build -logFile &lt;日志&gt;
/// 产物: E:/Dowond/001/out_kks/spreadwave.unity3d
/// </summary>
public class BuildBundle
{
    const string OutDir = "E:/Dowond/001/out_kks";
    const string ShaderPath = "Assets/SpreadWave.shader";
    const string MatPath = "Assets/SpreadWave.mat";
    const string BundleName = "spreadwave.unity3d";
    const string Tag = "[SPW-KKS]";

    [MenuItem("SpreadWave/Build Bundle (KKS)")]
    public static void Build()
    {
        AssetDatabase.Refresh(ImportAssetOptions.ForceSynchronousImport);

        Shader shader = AssetDatabase.LoadAssetAtPath<Shader>(ShaderPath);
        if (shader == null)
        {
            Debug.LogError(Tag + " shader missing: " + ShaderPath);
            EditorApplication.Exit(1);
            return;
        }

        EnsureAlwaysIncluded(shader);
        EnsureMaterial(MatPath, shader, "SpreadWave");

        if (!Directory.Exists(OutDir))
            Directory.CreateDirectory(OutDir);

        AssetBundleBuild build = new AssetBundleBuild();
        build.assetBundleName = BundleName;
        build.assetNames = new string[] { ShaderPath, MatPath };

        AssetBundleManifest manifest = BuildPipeline.BuildAssetBundles(
            OutDir,
            new AssetBundleBuild[] { build },
            BuildAssetBundleOptions.ChunkBasedCompression,
            BuildTarget.StandaloneWindows64);

        if (manifest == null)
        {
            Debug.LogError(Tag + " build failed");
            EditorApplication.Exit(2);
            return;
        }

        string built = OutDir + "/" + BundleName;
        Debug.Log(Tag + " built " + built + " (" + new FileInfo(built).Length + " bytes)");

        int code = Verify(built);
        AssetDatabase.Refresh();
        EditorApplication.Exit(code);
    }

    /// <summary>回读 bundle, 模拟 MaterialEditor 的 LoadAsset&lt;Shader&gt;(bundle, name) 方式</summary>
    static int Verify(string path)
    {
        AssetBundle bundle = AssetBundle.LoadFromFile(path);
        if (bundle == null)
        {
            Debug.LogError(Tag + " cannot reopen bundle: " + path);
            return 3;
        }

        int fail = 0;
        Shader sh = bundle.LoadAsset<Shader>("SpreadWave");
        if (sh == null)
        {
            Debug.LogError(Tag + " shader not found by name: SpreadWave");
            fail = 4;
        }
        else
        {
            Debug.Log(Tag + " shader name=" + sh.name + " supported=" + sh.isSupported);
            if (!sh.isSupported)
            {
                Debug.LogError(Tag + " shader compiled with errors: SpreadWave");
                fail = 5;
            }
        }

        Material[] mats = bundle.LoadAllAssets<Material>();
        for (int i = 0; i < mats.Length; i++)
            Debug.Log(Tag + " material: " + mats[i].name + " shader=" + (mats[i].shader != null ? mats[i].shader.name : "null"));

        bundle.Unload(true);
        return fail;
    }

    static void EnsureMaterial(string matPath, Shader shader, string matName)
    {
        Material mat = AssetDatabase.LoadAssetAtPath<Material>(matPath);
        if (mat == null)
        {
            mat = new Material(shader);
            mat.name = matName;
            AssetDatabase.CreateAsset(mat, matPath);
            AssetDatabase.SaveAssets();
        }
        else if (mat.shader != shader)
        {
            mat.shader = shader;
            EditorUtility.SetDirty(mat);
        }
    }

    /// <summary>加入 Always Included Shaders, 防止 shader 变体被裁剪导致进游戏变粉</summary>
    static void EnsureAlwaysIncluded(Shader shader)
    {
        Object[] settings = AssetDatabase.LoadAllAssetsAtPath("ProjectSettings/GraphicsSettings.asset");
        if (settings == null || settings.Length == 0)
        {
            Debug.LogWarning(Tag + " GraphicsSettings.asset not found, skip always-included");
            return;
        }

        SerializedObject so = new SerializedObject(settings[0]);
        SerializedProperty list = so.FindProperty("m_AlwaysIncludedShaders");
        if (list == null)
        {
            Debug.LogWarning(Tag + " no m_AlwaysIncludedShaders, skip");
            return;
        }

        for (int i = 0; i < list.arraySize; i++)
        {
            if (list.GetArrayElementAtIndex(i).objectReferenceValue == shader)
                return;
        }

        list.InsertArrayElementAtIndex(list.arraySize);
        list.GetArrayElementAtIndex(list.arraySize - 1).objectReferenceValue = shader;
        so.ApplyModifiedProperties();
        AssetDatabase.SaveAssets();
        Debug.Log(Tag + " always-include added: " + shader.name);
    }
}
