import sys
from configobj import ConfigObj

# Functions
# Author : @trungmmmmt
#
# SỬA 04/12: bản cũ không kiểm tra chỉ số tìm được. Khi phraseStart KHÔNG khớp,
# lineNumByPhrase trả -1, rồi fileReplaceRange(-1, endIndex) coi range(-1, n+1)
# là "xoá từ dòng 0 tới dòng n" -> nó ghi đè cả phần đầu file smali (.class,
# .super, các method trước đó) bằng nội dung vá. Không có lỗi nào được báo,
# chỉ có md5 đổi. Một lần đổi base ROM là đủ để phá file.
#
# Giờ: thiếu phraseStart hoặc phraseEnd thì dừng, in lý do ra stderr, exit 3 -
# người gọi so md5 sẽ thấy file không đổi, và đọc được đúng câu nào không khớp.

def lineNumByPhrase(phrase, source, isText=0, startsAt=0):
	if isText:
		if isText == 1 or isText == True:
			source = source.splitlines()
		for (i, line) in enumerate(source):
			if i >= startsAt and line.startswith(phrase):
				return i
	else:
		with open(source, 'r') as f:
			return lineNumByPhrase(phrase, f, 2, startsAt)
	return -1


def fileReplaceRange(filename, startIndex, endIndex, content):
	lines = []
	with open(filename, 'r') as f:
		lines = f.readlines()

	with open(filename, 'w') as f:
		wrote = False
		for i, line in enumerate(lines):
			if i not in range(startIndex, endIndex + 1):
				f.write(line)
			else:
				if not wrote:
					f.write(content + '\n')
					wrote = True


def firstLine(text):
	return (text or "").splitlines()[0] if (text or "").splitlines() else ""


def main(argv):
	if len(argv) < 3:
		sys.stderr.write("strRep: cần đúng 2 tham số: <patch.ini> <file.smali>\n")
		return 2

	ini = ConfigObj(str(argv[1]))
	if 'main' not in ini:
		sys.stderr.write("strRep: %s thiếu section [main]\n" % argv[1])
		return 2
	config = ini['main']
	replaceFile = str(argv[2])

	try:
		phraseStart = config['phraseStart']
		phraseEnd = config['phraseEnd']
		replaceWith = config['replaceWith']
	except KeyError as e:
		sys.stderr.write("strRep: %s thiếu khoá %s\n" % (argv[1], e))
		return 2

	# skipIf (tuỳ chọn): dấu hiệu cho biết bản vá đã nằm trong file rồi.
	# Không có nó thì chạy hai lần sẽ chèn hai khối (phraseStart vẫn còn đó).
	skipIf = config.get('skipIf')
	if skipIf:
		try:
			with open(replaceFile, 'r', encoding='utf-8', errors='replace') as f:
				if skipIf in f.read():
					return 4
		except OSError:
			pass

	startIndex = lineNumByPhrase(phraseStart, replaceFile)
	if startIndex < 0:
		sys.stderr.write(
			"strRep: KHONG thay phraseStart trong %s\n  cần dòng bắt đầu bằng: %s\n"
			% (replaceFile, firstLine(phraseStart)))
		return 3

	endIndex = lineNumByPhrase(phraseEnd, replaceFile, 0, startIndex)
	if endIndex < 0:
		sys.stderr.write(
			"strRep: KHONG thay phraseEnd trong %s (từ dòng %d)\n  cần dòng bắt đầu bằng: %s\n"
			% (replaceFile, startIndex + 1, firstLine(phraseEnd)))
		return 3

	if endIndex < startIndex:
		sys.stderr.write(
			"strRep: phraseEnd (dòng %d) nằm TRƯỚC phraseStart (dòng %d) - từ chối sửa\n"
			% (endIndex + 1, startIndex + 1))
		return 3

	fileReplaceRange(replaceFile, startIndex, endIndex, replaceWith)
	return 0


if __name__ == '__main__':
	sys.exit(main(sys.argv))
