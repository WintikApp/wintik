// Loaded into every Windows program (DYLD_INSERT_LIBRARIES, see Shims.swift). Older OpenGL games
// carry shaders that Apple's compiler takes more strictly than the Windows drivers they were
// written for. Cossacks 3 is one: units came out black and the ground broke into squares.
//   1. A shader that names no version is held to GLSL 1.10, where `1.0/size` with a whole
//      number is an error. If it doesn't compile, it is tried again as GLSL 1.20.
//   2. `float sum;` followed by `sum += x` starts from whatever the graphics chip has lying
//      about. Windows drivers give zero, so zero is written in.
// Shaders that name their version, Wine's own for Direct3D among them, are left alone, and one
// that still doesn't compile gets its own text back.
#define GL_SILENCE_DEPRECATION
#include <OpenGL/gl.h>
#include <OpenGL/glext.h>
#include <ctype.h>
#include <stdlib.h>
#include <string.h>

/// Only comments may stand before the version. Cossacks 3 has one in a comment.
static int namesVersion(const char *s) {
    for (;;) {
        while (isspace((unsigned char)*s)) s++;
        if (s[0] == '/' && s[1] == '/') { while (*s && *s != '\n') s++; }
        else if (s[0] == '/' && s[1] == '*') { s = strstr(s + 2, "*/"); if (!s) return 0; s += 2; }
        else break;
    }
    if (*s++ != '#') return 0;
    while (*s == ' ' || *s == '\t') s++;
    return !strncmp(s, "version", 7);
}

static int isWord(char c) { return isalnum((unsigned char)c) || c == '_'; }

/// The zero for a type that is worth starting from zero, or null.
static const char *zeroFor(const char *word, size_t length) {
    static const char *const types[][2] = {
        {"float", "0.0"}, {"vec2", "vec2(0.0)"}, {"vec3", "vec3(0.0)"}, {"vec4", "vec4(0.0)"}, {"int", "0"},
    };
    for (size_t i = 0; i < sizeof types / sizeof *types; i++)
        if (strlen(types[i][0]) == length && !strncmp(types[i][0], word, length)) return types[i][1];
    return NULL;
}

/// The end of a plain list of names, `a, b, c;`, or null when it holds anything else.
static const char *endOfNames(const char *s) {
    for (;;) {
        while (isspace((unsigned char)*s)) s++;
        if (!isalpha((unsigned char)*s) && *s != '_') return NULL;
        while (isWord(*s)) s++;
        while (isspace((unsigned char)*s)) s++;
        if (*s == ';') return s;
        if (*s++ != ',') return NULL;
    }
}

/// `head` and the shader, with `float a, b;` inside functions turned into `float a=0.0, b=0.0;`.
/// Lines stay where they were.
static char *rewrite(const char *head, const char *source) {
    // A name takes two characters or more in the source ("a,") and gains at most ten.
    char *text = malloc(strlen(head) + strlen(source) * 6 + 16);
    if (!text) return NULL;
    char *out = stpcpy(text, head);
    int braces = 0, parens = 0, fresh = 0;   // fresh: at the start of a statement
    for (const char *s = source; *s;) {
        if (s[0] == '/' && s[1] == '/') { while (*s && *s != '\n') *out++ = *s++; continue; }
        if (s[0] == '/' && s[1] == '*') {
            const char *end = strstr(s + 2, "*/");
            end = end ? end + 2 : s + strlen(s);
            while (s < end) *out++ = *s++;
            continue;
        }
        if (*s == '#') {   // a directive, with its continued lines
            while (*s && *s != '\n') { if (*s == '\\' && s[1]) *out++ = *s++; *out++ = *s++; }
            continue;
        }
        if (isWord(*s)) {
            const char *word = s;
            while (isWord(*s)) *out++ = *s++;
            const char *zero = fresh && braces > 0 && parens == 0 ? zeroFor(word, s - word) : NULL;
            const char *end = zero ? endOfNames(s) : NULL;
            fresh = 0;
            if (!end) continue;
            for (; s <= end; s++) {
                if (*s == ',' || *s == ';') { *out++ = '='; out = stpcpy(out, zero); }
                *out++ = *s;
            }
            fresh = 1;
            continue;
        }
        if (*s == '{') { braces++; fresh = 1; }
        else if (*s == '}') { braces--; fresh = 1; }
        else if (*s == ';') fresh = 1;
        else if (*s == '(') { parens++; fresh = 0; }
        else if (*s == ')') { parens--; fresh = 0; }
        else if (!isspace((unsigned char)*s)) fresh = 0;
        *out++ = *s++;
    }
    *out = 0;
    return text;
}

static int compiles(GLuint shader, const char *text) {
    GLint done = GL_FALSE;
    if (!text) return 0;
    glShaderSource(shader, 1, &text, NULL);
    glCompileShader(shader);
    glGetShaderiv(shader, GL_COMPILE_STATUS, &done);
    return done;
}

/// True when the shader has been compiled with a changed text.
static int compileOld(GLuint shader) {
    GLint length = 0;
    if (!glIsShader(shader)) return 0;
    glGetShaderiv(shader, GL_SHADER_SOURCE_LENGTH, &length);
    char *source = length > 1 ? malloc(length) : NULL;
    if (!source) return 0;
    glGetShaderSource(shader, length, NULL, source);
    int done = 0;
    if (!namesVersion(source)) {
        char *plain = rewrite("", source), *newer = rewrite("#version 120\n#line 1\n", source);
        done = compiles(shader, plain) || compiles(shader, newer);
        if (!done) { const char *own = source; glShaderSource(shader, 1, &own, NULL); }
        free(plain); free(newer);
    }
    free(source);
    return done;
}

static void compileShader(GLuint shader) { if (!compileOld(shader)) glCompileShader(shader); }
// The same objects under their older names.
static void compileShaderARB(GLhandleARB shader) { if (!compileOld((GLuint)(uintptr_t)shader)) glCompileShaderARB(shader); }

__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *new, *old; } swaps[] = {
    {(const void *)compileShader, (const void *)glCompileShader},
    {(const void *)compileShaderARB, (const void *)glCompileShaderARB},
};
