import os
import tempfile
import unittest
import zlib
from unittest.mock import MagicMock, patch

from bili_cli import (
    CliError,
    _build_audio_format_selector,
    _build_video_format_selector,
    _sanitize_input_url,
    _validate_video_url,
    build_parser,
    extract_video_id,
    main,
)
from bili_downloader.api import format_duration
from bili_downloader.auth import AuthConfig, _save_bilibili_cookies_netscape
from bili_downloader.danmaku import (
    _decode_danmaku_bytes,
    convert_bilibili_subtitle_json_to_srt,
    convert_danmaku_xml_to_ass,
)
from bili_downloader.exporter import export_metadata_files
from bili_downloader.url_utils import (
    _REDIRECT_CACHE,
    extract_page_number,
    normalize_parts_spec,
    parse_parts_spec,
    resolve_redirect,
    strip_page_param,
)


class TestExtractVideoId(unittest.TestCase):
    def test_extract_bvid_from_standard_url(self):
        video_id = extract_video_id("https://www.bilibili.com/video/BV1xx411c7mD")
        self.assertEqual(video_id.kind, "bvid")
        self.assertEqual(video_id.value, "BV1xx411c7mD")

    def test_extract_aid_from_standard_url(self):
        video_id = extract_video_id("https://www.bilibili.com/video/av170001")
        self.assertEqual(video_id.kind, "aid")
        self.assertEqual(video_id.value, "170001")

    def test_extract_bvid_with_long_query_params(self):
        video_id = extract_video_id(
            "https://www.bilibili.com/video/BV1NGHGzJEfx/?trackid=abc&track_id=def&source_id=5637"
        )
        self.assertEqual(video_id.kind, "bvid")
        self.assertEqual(video_id.value, "BV1NGHGzJEfx")

    def test_extract_bare_ids_and_bangumi(self):
        self.assertEqual(extract_video_id("BV1xx411c7mD").value, "BV1xx411c7mD")
        self.assertEqual(extract_video_id("av170001").value, "170001")
        ep = extract_video_id("https://www.bilibili.com/bangumi/play/ep123456")
        self.assertEqual(ep.kind, "ep_id")
        self.assertEqual(ep.value, "123456")
        ss = extract_video_id("ss45678")
        self.assertEqual(ss.kind, "season_id")
        self.assertEqual(ss.value, "45678")

    def test_extract_from_mobile_share_text(self):
        share_text = "【周杰伦 官方MV】 https://m.bilibili.com/video/BV1HcQxBuEBp?p=2 快来围观！"
        normalized = _validate_video_url(share_text)
        self.assertEqual(normalized, "https://www.bilibili.com/video/BV1HcQxBuEBp?p=2")
        self.assertEqual(extract_video_id(share_text).value, "BV1HcQxBuEBp")
        self.assertEqual(extract_page_number(share_text), 2)

    def test_raise_on_invalid_url(self):
        with self.assertRaises(CliError):
            extract_video_id("https://example.com/not-bilibili")

    def test_direct_bilibili_url_skips_network_redirect(self):
        with patch("bili_downloader.url_utils._require_requests") as mock_req:
            vid = extract_video_id("https://www.bilibili.com/video/BV1xx411c7mD")
            self.assertEqual(vid.value, "BV1xx411c7mD")
            mock_req.assert_not_called()

    def test_short_link_resolves_once_and_caches(self):
        _REDIRECT_CACHE.clear()
        fake_response = MagicMock()
        fake_response.url = "https://www.bilibili.com/video/BV1KgSdBZELv"
        fake_response.__enter__.return_value = fake_response
        fake_requests = MagicMock()
        fake_requests.get.return_value = fake_response

        with patch("bili_downloader.url_utils._require_requests", return_value=fake_requests):
            first = resolve_redirect("https://b23.tv/abcXYZ")
            second = resolve_redirect("https://b23.tv/abcXYZ")
            self.assertEqual(first, "https://www.bilibili.com/video/BV1KgSdBZELv")
            self.assertEqual(second, first)
            self.assertEqual(fake_requests.get.call_count, 1)
        _REDIRECT_CACHE.clear()


class TestFormatFallbackStrategy(unittest.TestCase):
    def test_video_format_prefers_high_then_fallback(self):
        selector = _build_video_format_selector("1080")
        self.assertTrue(selector.startswith("bestvideo[height<=1080]+bestaudio"))
        self.assertIn("/bestvideo[height<=720]+bestaudio", selector)
        self.assertIn("/bestvideo[height<=480]+bestaudio", selector)
        self.assertIn("/bestvideo[height<=360]+bestaudio", selector)
        self.assertTrue(selector.endswith("/best"))

    def test_video_format_supports_4k_and_codec_preference(self):
        selector_4k = _build_video_format_selector("2160", codec="h264")
        self.assertTrue(selector_4k.startswith("bestvideo[height<=2160][vcodec^=avc]+bestaudio"))
        self.assertIn("/bestvideo[height<=2160]+bestaudio", selector_4k)

        video_only = _build_video_format_selector("1080", codec="hevc", video_only=True)
        self.assertTrue(video_only.startswith("bestvideo[height<=1080][vcodec^=hev]"))
        self.assertNotIn("+bestaudio", video_only)

    def test_audio_format_prefers_high_then_fallback(self):
        selector = _build_audio_format_selector()
        self.assertTrue(selector.startswith("bestaudio[abr>=320]"))
        self.assertIn("/bestaudio[abr>=192]", selector)
        self.assertIn("/best[height<=720]", selector)
        self.assertTrue(selector.endswith("/best"))


class TestInputValidationAndParts(unittest.TestCase):
    def test_sanitize_shell_escaped_url(self):
        cleaned = _sanitize_input_url(
            r"https://www.bilibili.com/video/BV1Dk4y1j7oj\?spm_id_from\=333.788\&vd_source\=xxx\&p\=6"
        )
        self.assertIn("?spm_id_from=333.788&vd_source=xxx&p=6", cleaned)

    def test_validate_bilibili_url(self):
        self.assertIn("BV1xx411c7mD", _validate_video_url("https://www.bilibili.com/video/BV1xx411c7mD"))

    def test_validate_reject_non_bilibili_url(self):
        with self.assertRaises(CliError):
            _validate_video_url("https://example.com/video/BV1xx411c7mD")

    def test_search_command_removed(self):
        parser = build_parser()
        with self.assertRaises(SystemExit):
            parser.parse_args(["search", "python"])

    def test_parse_download_video_all_parts_and_4k_quality(self):
        parser = build_parser()
        args = parser.parse_args(
            [
                "download-video",
                "https://www.bilibili.com/video/BV1xx411c7mD",
                "--all-parts",
                "--quality",
                "2160",
                "--codec",
                "h264",
                "--danmaku",
            ]
        )
        self.assertTrue(args.all_parts)
        self.assertEqual(args.quality, "2160")
        self.assertEqual(args.codec, "h264")
        self.assertTrue(args.danmaku)

    def test_parts_spec_parsing_and_strip_page_param(self):
        self.assertEqual(parse_parts_spec("1, 3, 5-7, 6"), [1, 3, 5, 6, 7])
        self.assertEqual(normalize_parts_spec("1,2,3, 6, 8-9"), "1-3,6,8-9")
        self.assertEqual(
            strip_page_param("https://www.bilibili.com/video/BV1Dk4y1j7oj?p=6&vd_source=abc"),
            "https://www.bilibili.com/video/BV1Dk4y1j7oj?vd_source=abc",
        )
        with self.assertRaises(CliError):
            parse_parts_spec("5-2")
        with self.assertRaises(CliError):
            parse_parts_spec("0")


class TestDanmakuSubtitleAndMetadataExport(unittest.TestCase):
    def test_decode_raw_deflate_danmaku_and_convert_to_ass(self):
        sample_xml = (
            '<?xml version="1.0" encoding="UTF-8"?>'
            "<i>"
            '<d p="1.50,1,25,16777215,1700000000,0,abcd,1">前方高能</d>'
            '<d p="2.00,5,25,16711680,1700000001,0,abcd,2">顶部红字弹幕</d>'
            '<d p="3.25,4,25,65280,1700000002,0,abcd,3">底部绿字弹幕</d>'
            "</i>"
        )
        compressor = zlib.compressobj(level=6, wbits=-zlib.MAX_WBITS)
        raw_deflated = compressor.compress(sample_xml.encode("utf-8")) + compressor.flush()
        decoded = _decode_danmaku_bytes(raw_deflated)
        self.assertIn("前方高能", decoded)

        ass = convert_danmaku_xml_to_ass(decoded, title="测试弹幕")
        self.assertIn("[Script Info]", ass)
        self.assertIn("Title: 测试弹幕", ass)
        self.assertIn(r"\move(", ass)
        self.assertIn("前方高能", ass)
        # Red RGB 0xFF0000 -> ASS BGR &H0000FF&
        self.assertIn(r"\c&H0000FF&", ass)
        # Green RGB 0x00FF00 -> ASS BGR &H00FF00&
        self.assertIn(r"\c&H00FF00&", ass)

    def test_convert_subtitle_json_to_srt(self):
        sub_json = {
            "body": [
                {"from": 0.5, "to": 2.75, "content": "大家好，欢迎来到 C++ 教程"},
                {"from": 3.0, "to": 5.2, "content": "今天介绍编译器工作原理"},
            ]
        }
        srt = convert_bilibili_subtitle_json_to_srt(sub_json)
        self.assertIn("1\n00:00:00,500 --> 00:00:02,750\n大家好，欢迎来到 C++ 教程", srt)
        self.assertIn("2\n00:00:03,000 --> 00:00:05,200\n今天介绍编译器工作原理", srt)

    def test_cookie_netscape_file_and_metadata_archive(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cookie_path = os.path.join(tmpdir, "cookies.txt")
            _save_bilibili_cookies_netscape({"SESSDATA": "secret123", "DedeUserID": "42"}, cookie_path)
            self.assertTrue(os.path.isfile(cookie_path))
            mode = os.stat(cookie_path).st_mode & 0o777
            self.assertEqual(mode, 0o600)

            auth = AuthConfig(cookie_file=cookie_path)
            jar = auth.load_cookie_jar()
            self.assertIsNotNone(jar)

            fake_info = {
                "title": "测试视频标题",
                "description": "视频简介内容",
                "bvid": "BV1xx411c7mD",
                "aid": 170001,
                "url": "https://www.bilibili.com/video/BV1xx411c7mD",
                "pubdate_text": "2026-06-01 12:00",
                "duration_text": format_duration(3725),
                "owner": {"name": "测试UP主", "mid": 999},
                "stat": {"view": 1000, "danmaku": 50, "like": 200, "coin": 80, "favorite": 60},
                "pages": [
                    {"page": 1, "title": "第一集", "duration_text": "10:00"},
                    {"page": 2, "title": "第二集", "duration_text": "52:05"},
                ],
            }
            files = export_metadata_files(
                "https://www.bilibili.com/video/BV1xx411c7mD",
                tmpdir,
                info=fake_info,
            )
            self.assertEqual(len(files), 2)
            self.assertTrue(any(f.endswith(".info.json") for f in files))
            self.assertTrue(any(f.endswith(".info.md") for f in files))

    def test_doctor_command_runs_cleanly(self):
        exit_code = main(["doctor", "--json"])
        self.assertEqual(exit_code, 0)


if __name__ == "__main__":
    unittest.main()
