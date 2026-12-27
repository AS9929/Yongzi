// 系统自带 libarchive 的最小声明。iOS 和 macOS 的 SDK 提供这个库，但不带头文件，
// 这里只声明读取压缩包用到的几个函数，签名与 libarchive 3 的公开接口一致。
#ifndef ARCHIVE_MIN_H
#define ARCHIVE_MIN_H

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

struct archive;
struct archive_entry;

struct archive *archive_read_new(void);
int archive_read_support_filter_all(struct archive *);
int archive_read_support_format_all(struct archive *);
int archive_read_open_filename(struct archive *, const char *filename, size_t block_size);
int archive_read_next_header(struct archive *, struct archive_entry **);
ssize_t archive_read_data(struct archive *, void *, size_t);
int archive_read_free(struct archive *);
const char *archive_error_string(struct archive *);
// 第二个参数为 -1 时，返回已经从压缩包文件里读了多少字节。
int64_t archive_filter_bytes(struct archive *, int);

const char *archive_entry_pathname(struct archive_entry *);
const char *archive_entry_pathname_utf8(struct archive_entry *);
mode_t archive_entry_filetype(struct archive_entry *);
int archive_entry_is_encrypted(struct archive_entry *);

#endif
