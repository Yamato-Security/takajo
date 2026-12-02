# This is just an example to get you started. You may wish to put all of your
# tests into a single file, or separate them into multiple `test1`, `test2`
# etc. files (better names are recommended, just make sure the name starts with
# the letter 't').
#
# To run these tests, simply execute `nimble test`.

import unittest
import std/tables

import takajopkg/general
test "csv file path import":
  let expect_content = """rule_path
  test1.yml
  test2.yml
  test3.yml
  """
  let expect_table = newTable[string, seq[string]]()
  expect_table["no_data"] = @[
    "",
    "",
    ""
  ]
  expect_table["part_space"] = @[
    "space_1",
    "",
    "space_3"
  ]
  expect_table["rule_path"] = @[
    "test1.yml",
    "test2.yml",
    "test3.yml"
  ]
  writeFile("temp.csv", expect_content)
  check getHayabusaCsvData("./tests/data/1.csv", "no_data") == expect_table
  check getHayabusaCsvData("./tests/data/1.csv", "part_space") == expect_table
  check getHayabusaCsvData("./tests/data/1.csv", "rule_path") == expect_table

test "check getYMLLists":
  let expect = @["1.yml"]
  check getTargetExtFileLists("./tests", ".yml", false) == expect

test "check isGuid":
  check isGuid("365ABB72-3D4A-5CEB-0000-0010FA93FD00")
  check isGuid("{365ABB72-3D4A-5CEB-0000-0010FA93FD00}")
  check isGuid("{365abb72-3d4a-5ceb-0000-0010fa93fd00}")
  check not isGuid("")
  check not isGuid("N/A")
  check not isGuid("{365ABB72-3D4A-5CEB-0000-0010FA93FD00")
  check not isGuid("365ABB72-3D4A-5CEB-0000-0010FA93FD00}")
  check not isGuid("{{365ABB72-3D4A-5CEB-0000-0010FA93FD00}}")
  check not isGuid("365ABB72-3D4A-5CEB-0000-0010FA93FD0G")

test "check normalizeGuid":
  let expect = "{365ABB72-3D4A-5CEB-0000-0010FA93FD00}"
  check normalizeGuid("365ABB72-3D4A-5CEB-0000-0010FA93FD00") == expect
  check normalizeGuid("{365ABB72-3D4A-5CEB-0000-0010FA93FD00}") == expect
  check normalizeGuid("365abb72-3d4a-5ceb-0000-0010fa93fd00") == expect
  check normalizeGuid("{365abb72-3d4a-5ceb-0000-0010fa93fd00}") == expect
  check normalizeGuid("N/A") == "N/A"
  check normalizeGuid("") == ""

test "GUID validation checks every digit, separator and brace":
  let guid = "365ABB72-3D4A-5CEB-0000-0010FA93FD00"
  for i in 0 ..< guid.len:
    var invalid = guid
    invalid[i] = if guid[i] == '-': '0' else: '-'
    for value in [invalid, "{" & invalid & "}"]:
      check not isGuid(value)
      check normalizeGuid(value) == value
  for value in ["{" & guid & "]", "[" & guid & "}", guid & "\n", guid & "0"]:
    check not isGuid(value)
    check normalizeGuid(value) == value
  check normalizeGuid("{365Abb72-3d4A-5ceB-0000-0010fA93Fd00}") == "{" & guid & "}"
