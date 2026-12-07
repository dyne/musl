#include "jsapi.h"
#include "js/CompilationAndEvaluation.h"
#include "js/Context.h"
#include "js/GlobalObject.h"
#include "js/Initialization.h"
#include "js/Realm.h"
#include "js/SourceText.h"

int main()
{
    if (!JS_Init())
        return 1;
    JSContext *context = JS_NewContext(32 * 1024 * 1024);
    if (!context || !JS::InitSelfHostedCode(context))
        return 2;
    bool passed = false;
    {
        const JSClass global_class = {"SDKProbe", JSCLASS_GLOBAL_FLAGS, &JS::DefaultGlobalClassOps};
        JS::RealmOptions options;
        JS::RootedObject global(context, JS_NewGlobalObject(context, &global_class, nullptr,
                                                            JS::FireOnNewGlobalHook, options));
        if (!global)
            return 3;
        JSAutoRealm realm(context, global);
        if (!JS::InitRealmStandardClasses(context))
            return 4;
        const char script[] = "new Uint8Array([19, 23]).reduce((a, b) => a + b)";
        JS::SourceText<mozilla::Utf8Unit> source;
        JS::CompileOptions compile(context);
        JS::RootedValue result(context);
        passed = source.init(context, script, sizeof(script) - 1, JS::SourceOwnership::Borrowed) &&
                 JS::Evaluate(context, compile, source, &result) && result.isInt32() && result.toInt32() == 42;
    }
    JS_DestroyContext(context);
    JS_ShutDown();
    return !passed;
}
