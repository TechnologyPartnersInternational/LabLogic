import {describe,expect,it} from 'vitest';
import {DEFAULT_PROJECT_NUMBER_FORMAT,isProjectNumberFormat} from './projectNumbering';
describe('project numbering format',()=>{
 it.each([DEFAULT_PROJECT_NUMBER_FORMAT,'LAB/{YYYY}/{SEQ:3}','{YYYY}.{SEQ:8}','A_{YYYY}-{SEQ:5}-B'])('accepts %s',value=>expect(isProjectNumberFormat(value)).toBe(true));
 it.each(['','{SEQ:4}','{YYYY}','{YYYY}-{SEQ:2}','{YYYY}-{SEQ:9}','{YYYY}-{YYYY}-{SEQ:4}','{YYYY}-{SEQ:4}-{SEQ:4}','{SEQ:4}-{YYYY}','A {YYYY}-{SEQ:4}','a'.repeat(50)+'{YYYY}{SEQ:4}'])('rejects %s',value=>expect(isProjectNumberFormat(value)).toBe(false));
});
