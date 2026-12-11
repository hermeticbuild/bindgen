load("@llvm-project//:vars.bzl", "LLVM_VERSION_MAJOR")
load("@tar.bzl", "mtree_mutate", "mtree_spec")
load("@tar.bzl//tar:tar.bzl", "tar")

# Clang's builtin headers (stddef.h, stdint.h, immintrin.h, ...) from the same
# LLVM as the embedded libclang. libclang only finds them through -resource-dir,
# and headers from another Clang version can fail to parse.
_BUILTIN_HEADERS = "@llvm-project//clang:builtin_headers_files"

def _release_mtree_impl(ctx):
    content = "%s uid=0 gid=0 time=1672560000 mode=0755 type=file content=$(location %s)\n" % (
        ctx.attr.binary_name,
        str(ctx.attr.binary.label),
    )
    content = ctx.expand_location(content, targets = [ctx.attr.binary])

    output = ctx.actions.declare_file(ctx.attr.name)
    ctx.actions.write(output = output, content = content)

    return [DefaultInfo(files = depset([output]))]

_release_mtree = rule(
    implementation = _release_mtree_impl,
    attrs = {
        "binary": attr.label(allow_single_file = True, mandatory = True),
        "binary_name": attr.string(mandatory = True),
    },
)

def release_archive(name, binary, binary_name):
    """An archive with the bindgen binary and Clang's builtin headers.

    The headers are in lib/clang/<LLVM major>/include, so the matching
    -resource-dir is lib/clang/<LLVM major> under the extraction directory.

    Args:
        name: Name of the archive target.
        binary: The bindgen binary.
        binary_name: The binary's file name in the archive.
    """
    mtree_spec(
        name = name + "_headers_mtree_",
        srcs = [_BUILTIN_HEADERS],
    )

    mtree_mutate(
        name = name + "_headers_mtree",
        mtree = name + "_headers_mtree_",
        strip_prefix = "clang/lib/Headers",
        package_dir = "lib/clang/{}/include".format(LLVM_VERSION_MAJOR),
    )

    _release_mtree(
        name = name + "_binary_mtree",
        binary = binary,
        binary_name = binary_name,
    )

    native.genrule(
        name = name + "_mtree",
        srcs = [
            name + "_binary_mtree",
            name + "_headers_mtree",
        ],
        outs = [name + "_mtree.spec"],
        cmd = "cat $(SRCS) > $@",
    )

    tar(
        name = name,
        srcs = [binary, _BUILTIN_HEADERS],
        args = [
            "--options",
            "zstd:compression-level=22",
        ],
        compress = "zstd",
        mtree = name + "_mtree",
    )
